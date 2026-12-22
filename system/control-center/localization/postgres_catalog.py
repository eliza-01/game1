"""PostgreSQL source and file projections for game translations."""
from contextlib import contextmanager
import json
from pathlib import Path

from services.economy_postgres import EconomyDatabase
from services.sound_timelines import atomic_text
from .catalog import npc_role_source, read_catalog, render_luau, validate_catalog


class LocalizationCatalog:
    def __init__(self, root):
        self.root = Path(root)
        self.database = EconomyDatabase(self.root)

    def initialize(self):
        self.database.migrate()
        with self.database.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
            if not db.execute('SELECT 1 FROM game_localization_locales LIMIT 1').fetchone():
                seed = read_catalog(self.root)
                with db.cursor() as cursor:
                    cursor.executemany('INSERT INTO game_localization_locales VALUES (%s,%s,%s,%s)',
                                       [(locale, name, i, locale == seed['defaultLocale'])
                                        for i, (locale, name) in enumerate(seed['locales'].items())])
                    for order, (group, phrases) in enumerate(seed['groups'].items()):
                        cursor.executemany('INSERT INTO game_localization_keys VALUES (%s,%s,%s,%s,%s)',
                                           [(key, group, order, i, entry['source'])
                                            for i, (key, entry) in enumerate(phrases.items())])
                        cursor.executemany('INSERT INTO game_localization_translations VALUES (%s,%s,%s)',
                                           [(key, locale, text) for key, entry in phrases.items()
                                            for locale, text in entry['translations'].items()])
            self._insert_npc_dialog_text(db)
            seed = json.loads(Path(__file__).with_name('death-respawn-text-v1.json').read_text(encoding='utf-8'))
            self._insert_text(db, 'hud', seed)
            self._insert_bow_ammo_text(db)
        self.export()

    def add_npc_dialog_text(self):
        """Add only the versioned missing NPC rows; no schema migration or file writes."""
        with self.database.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
            return self._insert_npc_dialog_text(db)

    def _insert_npc_dialog_text(self, db):
        seed = json.loads(Path(__file__).with_name('npc-dialog-text-v1.json').read_text(encoding='utf-8'))
        return self._insert_text(db, 'quests', seed)

    def add_bow_ammo_text(self):
        """Install the three missing ammo keys only, preserving edited translations."""
        with self.database.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
            return self._insert_bow_ammo_text(db)

    def _insert_bow_ammo_text(self, db):
        seed = json.loads(Path(__file__).with_name('bow-ammo-text-v1.json').read_text(encoding='utf-8'))
        return tuple(key for category, rows in seed.items() for key in self._insert_text(db, category, rows))

    def _insert_text(self, db, category, seed):
        present = {row['text_key'] for row in db.execute(
            'SELECT text_key FROM game_localization_keys WHERE text_key=ANY(%s)', (list(seed),))}
        patch = {key: value for key, value in seed.items() if key not in present}
        if not patch:
            return ()
        current = self._snapshot(db)
        current['groups'][category].update(patch)
        # Reject incomplete locales, duplicate source text and malformed keys before any writes.
        validate_catalog(current)
        order = db.execute("SELECT category_position, max(position) AS position "
                           "FROM game_localization_keys WHERE category=%s GROUP BY category_position", (category,)).fetchone()
        for offset, (key, row) in enumerate(patch.items(), 1):
            db.execute('INSERT INTO game_localization_keys VALUES (%s,%s,%s,%s,%s)',
                       (key, category, order['category_position'], order['position'] + offset, row['source']))
            with db.cursor() as cursor:
                cursor.executemany('INSERT INTO game_localization_translations VALUES (%s,%s,%s)',
                                   [(key, locale, text) for locale, text in row['translations'].items()])
        return tuple(patch)

    @contextmanager
    def edit_role_labels(self, rows):
        """Write only the requested en/ru slots; leave all other locales in place."""
        if not rows:
            yield False
            return
        projection_started = False
        try:
            with self.database.connect() as db:
                db.execute('SELECT pg_advisory_xact_lock(1748022)')
                original = self._snapshot(db)
                pending = {}
                for key, translations in rows.items():
                    identity = npc_role_source(key)
                    if not identity or set(translations) != {'en-us', 'ru-ru'} or not translations['en-us']:
                        raise ValueError('Invalid NPC role localization')
                    if key not in original['groups']['actors']:
                        pending[key] = {'source': identity, 'translations': {
                            locale: value for locale, value in translations.items() if value}}
                    else:
                        for locale, value in translations.items():
                            if value:
                                db.execute(
                                    'INSERT INTO game_localization_translations VALUES (%s,%s,%s) '
                                    'ON CONFLICT(text_key,locale) DO UPDATE SET translation=EXCLUDED.translation '
                                    'WHERE game_localization_translations.translation IS DISTINCT FROM EXCLUDED.translation',
                                    (key, locale, value))
                            else:
                                db.execute('DELETE FROM game_localization_translations WHERE text_key=%s AND locale=%s',
                                           (key, locale))
                self._insert_text(db, 'actors', pending)
                updated = self._snapshot(db)
                changed = updated != original
                if changed:
                    projection_started = True
                    self._write_projection(updated)
                # Called under the quest catalog lock; no reader observes mixed editor revisions.
                yield changed
        except Exception:
            if projection_started:
                # The connection context rolled back (or reconciled an uncertain commit);
                # the database remains the authority for the generated dictionaries.
                self.export()
            raise

    def snapshot(self):
        with self.database.connect() as db:
            db.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY')
            return self._snapshot(db)

    @staticmethod
    def _snapshot(db):
        locales = db.execute('SELECT * FROM game_localization_locales ORDER BY position').fetchall()
        keys = db.execute('SELECT * FROM game_localization_keys ORDER BY category_position, position').fetchall()
        values = db.execute('SELECT * FROM game_localization_translations').fetchall()
        translated = {(row['text_key'], row['locale']): row['translation'] for row in values}
        groups = {}
        names = {row['locale']: row['display_name'] for row in locales}
        for row in keys:
            key = row['text_key']
            groups.setdefault(row['category'], {})[key] = {
                'source': row['source'],
                'translations': {locale: translated[key, locale] for locale in names if (key, locale) in translated},
            }
        return validate_catalog(dict(schemaVersion=1,
                                     defaultLocale=next((r['locale'] for r in locales if r['is_default']), None),
                                     locales=names, groups=groups))

    def export(self):
        self._write_projection(self.snapshot())

    def _write_projection(self, data):
        atomic_text(self.root / 'assets/manifests/game-localization.json',
                    json.dumps(data, ensure_ascii=False, indent=2) + '\n')
        atomic_text(self.root / 'src/shared/localization/GameTextCatalog.luau', render_luau(data))

    def verify(self):
        data = self.snapshot()
        if (read_catalog(self.root) != data or
                (self.root / 'src/shared/localization/GameTextCatalog.luau').read_text(encoding='utf-8') != render_luau(data)):
            raise ValueError('Game localization projections are stale')
