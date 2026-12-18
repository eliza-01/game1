"""PostgreSQL source and file projections for game translations."""
import json
from pathlib import Path

from services.economy_postgres import EconomyDatabase
from services.sound_timelines import atomic_text
from .catalog import read_catalog, render_luau, validate_catalog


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
        self.export()

    def add_npc_dialog_text(self):
        """Add only the versioned missing NPC rows; no schema migration or file writes."""
        with self.database.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
            return self._insert_npc_dialog_text(db)

    def _insert_npc_dialog_text(self, db):
        seed = json.loads(Path(__file__).with_name('npc-dialog-text-v1.json').read_text(encoding='utf-8'))
        return self._insert_text(db, 'quests', seed)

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
