from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from location_asset_store import LocationAssetStore
from migrations.m803d_retire_christmas_trees import migrate, KEEP, RETIRE, MANIFEST, REGISTRY, STREAMING, LAYOUT, INSPECTIONS
from services.location_streaming_config import LocationStreamingConfig
from services.place_registry.catalog import build_catalog
import test_m454_flora_migration_and_mesh_atlases as fixtures


class ChristmasRetirementM803d(unittest.TestCase):
    def test_scoped_retirement_and_repeat(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            store = LocationAssetStore(root)
            for slug in sorted(RETIRE | {KEEP, 'other_tree'}):
                fixtures.FloraM454.add_asset(store, slug, 'tree')
            with store.connect() as db:
                db.execute('INSERT INTO location_asset_slug_aliases(old_slug,current_slug,renamed_at) VALUES (?,?,?)', ('christmas_tree', 'christmas_tree_01', 1))
                db.execute('INSERT INTO texture_atlas_families(id,atlas_key,created_at) VALUES (?,?,?)', (1,'shared_tree',1))
                db.execute('''INSERT INTO texture_atlas_variants
                    (id,family_id,width,height,filename,original_filename,source_path,source_sha256,uses_alpha,published_id,published_sha256,created_at)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,?)''', (7,1,8,8,'shared_tree_8x8_atlas.png','shared_tree_8x8_atlas.png','unused.png','f'*64,0,'987654','f'*64,1))
            for slug in RETIRE | {KEEP}:
                store.atlases.bind('location_asset', slug, 7)
            store.export()
            before = store.get(KEEP)
            unrelated = store.get('other_tree')
            cfg = LocationStreamingConfig(root)
            cfg.read(RETIRE | {KEEP, 'other_tree'})
            cfg.save({'modes': {slug: 'full' for slug in RETIRE | {KEEP}}}, RETIRE | {KEEP, 'other_tree'})
            original_settings = cfg.read()
            layout = root / LAYOUT
            layout.write_text(json.dumps({'records': [{'locationAssetId': s} for s in ('christmas_tree',*sorted(RETIRE),KEEP,'other_tree')], 'summary': {'placed': 5}}))
            (root / INSPECTIONS).mkdir(parents=True)
            for slug in RETIRE | {KEEP, 'christmas_tree'}:
                (root / INSPECTIONS / f'{slug}.json').write_text('{}')
            result = migrate(root)
            self.assertEqual({row['slug'] for row in result['retired']}, RETIRE)
            self.assertEqual(store.get(KEEP), before)
            self.assertEqual(store.get('other_tree'), unrelated)
            self.assertEqual({row['slug'] for row in store.snapshot()['items']}, {KEEP,'other_tree'})
            self.assertEqual(store.snapshot()['aliases'], {})
            self.assertEqual(store.atlases.binding('location_asset',KEEP)['variant_id'], 7)
            self.assertEqual(store.atlases.get_variant(7)['published_id'], '987654')
            for slug in RETIRE:
                self.assertIsNone(store.atlases.binding('location_asset',slug))
            for section in ('modes','assetDistances'):
                self.assertEqual(cfg.read()[section], {s:v for s,v in original_settings[section].items() if s not in RETIRE})
            self.assertEqual(json.loads(layout.read_text())['summary']['placed'], 2)
            self.assertTrue((root / INSPECTIONS / f'{KEEP}.json').exists())
            self.assertEqual({row['slug'] for row in build_catalog(store)['items']}, {KEEP,'other_tree'})
            for slug in RETIRE:
                self.assertNotIn('"'+slug+'"', (root/REGISTRY).read_text())
            self.assertTrue((root/result['backup']/'game1.db').is_file())
            self.assertTrue((root/result['backup']/MANIFEST).is_file())
            self.assertTrue(migrate(root)['alreadyMigrated'])

    def test_missing_keeper_refuses_without_deleting(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            store = LocationAssetStore(root)
            fixtures.FloraM454.add_asset(store, 'christmas_tree_01', 'tree')
            with self.assertRaisesRegex(ValueError, 'refusing deletion'):
                migrate(root)
            self.assertIsNotNone(store.get('christmas_tree_01'))


if __name__ == '__main__':
    unittest.main()
