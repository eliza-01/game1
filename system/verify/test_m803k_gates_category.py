"""Gates is an additive authoring category, not a new game mechanic."""
import json
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from location_asset_store import LocationAssetStore
from services import location_asset_taxonomy as taxonomy


class GatesCategoryM803k(unittest.TestCase):
    def test_registration_edit_and_export(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            store = LocationAssetStore(root)
            fbx = root / 'gate_fixture.fbx'
            fbx.write_bytes(b'fixture FBX')
            row = store.register({'nameEn': 'Gate Fixture', 'category': 'gates',
                                  'modelSourcePath': str(fbx), 'appearanceMode': 'material'})
            self.assertEqual(row['category_label'], 'Gates')
            self.assertIn('/gates/', row['model_path'])
            with store.connect() as db:
                db.execute("INSERT INTO location_assets(slug,name_en,category,model_asset_id,created_at,updated_at) VALUES('gates_01','Gates 01','defence','123456',1,1)")
            store = LocationAssetStore(root)
            old = store.get('gates_01')
            self.assertEqual(old['category'], 'defence')
            updated = store.rename_identity('gates_01', {'slug': 'gates_01', 'nameEn': 'Gates 01',
                'category': 'gates', 'destructible': False, 'expectedRevision': old['revision']})
            self.assertEqual(updated['category'], 'gates')
            self.assertEqual(updated['model_asset_id'], old['model_asset_id'])
            self.assertEqual(updated['model_path'], old['model_path'])
            self.assertEqual(store.aliases_for('gates_01'), [])
            manifest = json.loads((root / 'assets/manifests/location-assets.json').read_text())
            self.assertEqual(next(c for c in manifest['options']['categories'] if c['id'] == 'gates'),
                             {'id': 'gates', 'label': 'Gates', 'group': 'structure'})
            self.assertEqual({row['slug']:row['category'] for row in manifest['items']},
                             {'gate_fixture': 'gates', 'gates_01': 'gates'})
            self.assertIn('category = "gates"', (root / 'src/shared/world/LocationAssetRegistry.luau').read_text())

    def test_studio_and_web_contract(self):
        manager = (ROOT / 'system/studio-plugin/modules/DecoManager.luau').read_text()
        placement = (ROOT / 'system/studio-plugin/modules/DecoPlacement.luau').read_text()
        order = re.search(r'local CATEGORY_ORDER = \{([^}]+)\}', manager).group(1)
        self.assertEqual(tuple(re.findall(r'"([^"]+)"', order)), taxonomy.CATEGORIES)
        self.assertLessEqual(len(taxonomy.CATEGORIES), 20)  # four existing rows of five
        self.assertIn('gates="Gates"', manager)
        self.assertIn('gates = "Gates"', placement)
        ui = (ROOT / 'system/control-center/static/index.html').read_text()
        self.assertIn('Structure · light · fence · ladder · bridge · pillar · post · defence · gates', ui)
