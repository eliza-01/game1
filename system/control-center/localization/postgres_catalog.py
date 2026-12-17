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
        self.export()

    def snapshot(self):
        with self.database.connect() as db:
            db.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY')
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
        data = self.snapshot()
        atomic_text(self.root / 'assets/manifests/game-localization.json',
                    json.dumps(data, ensure_ascii=False, indent=2) + '\n')
        atomic_text(self.root / 'src/shared/localization/GameTextCatalog.luau', render_luau(data))

    def verify(self):
        data = self.snapshot()
        if (read_catalog(self.root) != data or
                (self.root / 'src/shared/localization/GameTextCatalog.luau').read_text(encoding='utf-8') != render_luau(data)):
            raise ValueError('Game localization projections are stale')
