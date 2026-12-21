"""Run against an explicitly disposable, empty local game1_rusty_test_* database."""
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'system/tools'), str(ROOT / 'system/control-center')]
from api import items
from api.read_world import route as read_world
from localization.postgres_catalog import LocalizationCatalog
from services.economy_catalog import EconomyCatalog
from services import item_catalog
import rusty_weapon_series as series


@unittest.skipUnless(os.environ.get('GAME1_TEST_RUSTY_DSN'), 'Needs a disposable local PostgreSQL')
class RustySeries(unittest.TestCase):
    def test_presentation_roundtrip(self):
        import psycopg
        from psycopg.conninfo import conninfo_to_dict
        from psycopg.rows import dict_row
        dsn = os.environ['GAME1_TEST_RUSTY_DSN']
        cfg = conninfo_to_dict(dsn)
        self.assertIn(cfg.get('host'), ('127.0.0.1', 'localhost'))
        self.assertRegex(cfg.get('dbname', ''), r'^game1_rusty_test_[a-z0-9]+$')
        with psycopg.connect(dsn) as db:
            self.assertIsNone(db.execute("SELECT to_regclass('economy_items')").fetchone()[0])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name in (item_catalog.MANIFEST, 'assets/manifests/game-localization.json',
                         'config/balance/gameplay.json'):
                dst = root/name
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT/name, dst)
            p = root/item_catalog.MANIFEST
            seed = json.loads(p.read_text(encoding='utf-8'))
            p2 = root/'assets/manifests/game-localization.json'
            locseed = json.loads(p2.read_text(encoding='utf-8'))
            for ident, slug, model, _, _, _, old_name, old_icon in series.SERIES:
                entry = next(i for i in seed['items'] if i['id'] == ident)
                self.assertEqual((entry['slug'],entry['modelSlug']), (slug, model))
                entry.update(name=old_name, iconKey=old_icon)
                locseed['groups']['items'].pop('items.'+slug, None)
            p.write_text(json.dumps(seed,ensure_ascii=False),encoding='utf-8')
            p2.write_text(json.dumps(locseed,ensure_ascii=False),encoding='utf-8')
            cat = EconomyCatalog(root, SimpleNamespace(list=lambda: []))
            loc = LocalizationCatalog(root)
            for store in (cat, loc):
                store.database.connect = lambda: psycopg.connect(dsn, row_factory=dict_row)
                store.database.migrations = ROOT/'system/control-center/migrations/economy_postgres'
            cat.initialize()
            loc.initialize()
            get = lambda: items.read(urlparse('/api/items'), {'items':cat})[1]
            original = get()
            lookup = lambda rows: {r['id']:r for r in rows['items']}
            orig = lookup(original)
            run = lambda **kw: series.update(cat,loc,**kw)
            plan = run()
            self.assertEqual(get(),original)
            with self.assertRaisesRegex(ValueError,'preview again'):
                run(apply='stale')
            with self.assertRaisesRegex(ValueError,'Publish and assign'):
                run(icons=True)
            result=run(apply=plan['fingerprint'])
            self.assertEqual((result['itemsChanged'],result['labelsAdded']), (4,4))
            after = lookup(get())
            for ident,slug,_,icon,en,ru,_,_ in series.SERIES:
                self.assertEqual(after[ident]['name'],en)
                self.assertEqual(after[ident]['iconKey'],orig[ident]['iconKey'])
                self.assertEqual(after[ident]['id'],orig[ident]['id'])
                self.assertEqual(after[ident]['balanceId'],orig[ident]['balanceId'])
            self.assertEqual(set(after),set(orig))
            self.assertEqual(after[61],orig[61])
            self.assertEqual(run(apply=run()['fingerprint'])['itemsChanged'],0)
            code, locview=read_world(urlparse('/api/options/languages'),{'localization':loc}, lambda:{})
            self.assertEqual(code,200)
            for _,slug,_,_,en,ru,_,_ in series.SERIES:
                self.assertEqual(locview['groups']['items']['items.'+slug]['translations'],{'en-us':en,'ru-ru':ru})
            with cat.database.connect() as db:
                db.execute("INSERT INTO game_localization_translations VALUES('items.weapon_stub_001','fr-fr','Épée rouillée')")
            # The atlas publisher has its own real registry/parity tests. Here inject its
            # positive gate only to test item transaction semantics under an approved atlas.
            with patch.object(series,'check_art'):
                result=run(icons=True,apply=run(icons=True)['fingerprint'])
                self.assertEqual((result['itemsChanged'],result['labelsAdded']),(4,0))
                self.assertEqual(run(icons=True,apply=run(icons=True)['fingerprint'])['itemsChanged'],0)
            final=get()
            self.assertTrue(final['options']['runtimeProjectionReady'])
            self.assertTrue({'rusty_sabre','rusty_club','rusty_fist_blade','arrow_quiver','potion'} <= set(final['options']['iconKeys']))
            for ident,_,_,icon,_,_,_,_ in series.SERIES:
                row=lookup(final)[ident]
                self.assertEqual(row['iconKey'],icon)
                self.assertEqual(row['publishedRevision'],orig[ident]['publishedRevision'])
            self.assertEqual(loc.snapshot()['groups']['items']['items.weapon_stub_001']['translations']['fr-fr'],'Épée rouillée')
            cat.verify(); loc.verify()


if __name__ == '__main__':
    unittest.main()
