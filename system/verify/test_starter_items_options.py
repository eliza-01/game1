"""Exercise the actual Options routes against an isolated copy of the active catalog."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api import read_world, write_world
from options_store import OptionsStore
from services.starter_items import BAG_SLOTS

PATH = '/api/options'
CHOICES = PATH + '/starter-items'
FILES = ('assets/manifests/options.json', 'assets/manifests/items.json',
         'assets/manifests/weapons.json', 'config/balance/gameplay.json', 'src/shared/balance/ToolProfileData.model.json')
STARTER = [{'itemId': 5, 'quantity': 1, 'equip': True},
           {'itemId': 1, 'quantity': 3},
           {'itemId': 61, 'quantity': 2},
           {'itemId': 40, 'quantity': 1}]
WORLD_DEPS = ('deco_layouts', 'location_assets', 'locations', 'monster_spawns', 'npc_place_spawn',
              'npc_register_spawn', 'npc_spawns', 'publication_credentials', 'request_active_studio_save',
              'run_timeline_editor_bridge', 'sync_monster_to_studio', 'timelines')


def setup(root):
    for name in FILES:
        target = root / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, target)
    # This fixture proves the optional feature on a no-roster server regardless
    # of current user settings; user's files are never written.
    path = root / FILES[0]
    doc = json.loads(path.read_text(encoding='utf-8'))
    doc.pop('starterItems', None)
    doc['characterCreation']['enabled'] = False
    path.write_text(json.dumps(doc), encoding='utf-8')


def api(store, method='GET', path=PATH, data=None):
    if method == 'GET':
        return read_world.route(urlparse(path), {'options': store}, {})
    return write_world.route(path, lambda: data, {'options_store': store, **dict.fromkeys(WORLD_DEPS)})


class StarterItemsOptions(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        setup(self.root)
        self.store = OptionsStore(self.root)

    def inputs(self):
        return self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()

    def save(self, *rows, expected=None):
        data = {'starterItems': list(rows)}
        if expected is not None:
            data['starterItemsExpected'] = expected
        return api(self.store, 'POST', data=data)

    def test_default_does_not_change_live_legacy_settings_or_projection(self):
        before = self.inputs()
        response, view = api(self.store)
        self.assertEqual(response, 200)
        self.assertEqual(view['starterItems'], [])
        self.assertNotIn('starterItemChoices', view)
        self.assertNotIn('starterItems = ', self.store.registry_path.read_text(encoding='utf-8'))
        self.assertEqual(self.inputs(), before)
        self.assertRegex((ROOT / 'src/shared/inventory/DevInventoryConfig.luau').read_text(encoding='utf-8'),
                         rf'InventorySlots\s*=\s*{BAG_SLOTS}\b')

    def test_authored_catalog_includes_gold_and_an_unbound_tool(self):
        response, view = api(self.store, path=CHOICES)
        self.assertEqual(response, 200)
        rows = {row['itemId']: row for row in view['items']}
        self.assertEqual(rows[61]['maxStack'], 9999)
        self.assertFalse(rows[61]['canEquip'])
        self.assertFalse(rows[40]['canEquip'])
        self.assertTrue(rows[5]['canEquip'])
        self.assertTrue(rows[8]['canEquip'])  # A regular two-handed bow can equip through its usual sockets.
        self.assertTrue(rows[39]['canEquip'])

    def test_bound_rod_is_a_valid_noncombat_starter_equipment(self):
        path = self.root / 'assets/manifests/items.json'
        data = json.loads(path.read_text(encoding='utf-8'))
        rod = next(row for row in data['items'] if row['id'] == 63)
        rod['modelSlug'] = 'fixture_rod'
        path.write_text(json.dumps(data), encoding='utf-8')
        path = self.root / 'assets/manifests/weapons.json'
        data = json.loads(path.read_text(encoding='utf-8'))
        data['items'].append(dict(slug='fixture_rod', status='PUBLISHED', model_asset_id='123456',
                                  server_storage_path='ServerStorage.weapons.fishing_rod.fixture_rod.model.fixture_rod'))
        path.write_text(json.dumps(data), encoding='utf-8')
        choice = next(row for row in api(self.store, path=CHOICES)[1]['items'] if row['itemId'] == 63)
        self.assertTrue(choice['canEquip'])
        self.assertEqual(self.save(dict(itemId=63, quantity=1, equip=True))[0], 200)

    def test_response_manifest_and_generated_luau_round_trip(self):
        self.assertEqual(self.save(*STARTER, expected=[])[0], 200)
        reopened = OptionsStore(self.root)
        self.assertEqual(api(reopened)[1]['starterItems'], STARTER)
        manifest = json.loads(reopened.manifest_path.read_text(encoding='utf-8'))
        self.assertEqual(manifest['starterItems'], STARTER)
        compiled = reopened.registry_path.read_text(encoding='utf-8')
        for fragment in ('starterItems = table.freeze', 'itemId = 5,', 'equip = true,', 'itemId = 61,', 'itemId = 40,'):
            self.assertIn(fragment, compiled)
        self.assertEqual(self.save(expected=STARTER)[1]['starterItems'], [])
        self.assertIn('starterItems = table.freeze({}),', reopened.registry_path.read_text(encoding='utf-8'))

    def test_arrows_are_ordinary_stock_for_options(self):
        choice = next(row for row in api(self.store, path=CHOICES)[1]['items'] if row['itemId'] == 62)
        self.assertEqual(choice, {'itemId': 62, 'name': 'Arrows', 'iconKey': 'arrow_quiver',
                                  'maxStack': 200, 'canEquip': False})
        arrows = [{'itemId': 62, 'quantity': 20}]
        self.assertEqual(self.save(*arrows)[0], 200)
        self.assertEqual(api(self.store)[1]['starterItems'], arrows)
        self.assertIn('itemId = 62,', self.store.registry_path.read_text(encoding='utf-8'))

    def test_bad_ids_repeats_wrong_equip_over_capacity_and_stale_editor_no_writes(self):
        self.assertEqual(self.save(*STARTER)[0], 200)
        before = self.inputs()
        for rows in ([dict(itemId=888, quantity=1)], [dict(itemId=True, quantity=1)],
                     [dict(itemId=5, quantity=-1)], [dict(itemId=5, quantity=1.5)],
                     [dict(itemId=5, quantity=True)], [dict(itemId=5, quantity=1, equip='true')],
                     [dict(itemId=5, quantity=1), dict(itemId=5, quantity=2)],
                     [dict(itemId=61, quantity=1, equip=True)], [dict(itemId=40, quantity=1, equip=True)],
                     [dict(itemId=5, quantity=1, equip=True), dict(itemId=6, quantity=1, equip=True)],
                     [dict(itemId=5, quantity=30), dict(itemId=61, quantity=1)]):
            with self.subTest(rows=rows):
                self.assertEqual(self.save(*rows)[0], 400)
                self.assertEqual(self.inputs(), before)
        self.assertEqual(self.save(expected=[])[0], 400)
        self.assertEqual(self.inputs(), before)

    def test_missing_external_template_does_not_break_other_options(self):
        self.assertEqual(self.save(*STARTER)[0], 200)
        path = self.root / FILES[1]
        path.write_text('broken', encoding='utf-8')
        self.assertEqual(api(self.store, path=CHOICES)[1], {'items': [], 'slots': 30, 'available': False})
        self.assertEqual(api(self.store, 'POST', data={'playerJump': {'heightMultiplier': 2.1}})[0], 200)
        self.assertEqual(api(self.store)[1]['starterItems'], STARTER)
        self.assertEqual(self.save(expected=STARTER)[0], 200)


if __name__ == '__main__':
    if len(sys.argv)>1 and sys.argv[1]=='--projection':
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            setup(root)
            store = OptionsStore(root)
            status,payload = api(store,'POST', data={'starterItems':STARTER})
            assert status==200,payload
            sys.stdout.buffer.write(store.registry_path.read_bytes())
    elif len(sys.argv)>1 and sys.argv[1]=='--browser':
        root = Path(sys.argv[2])
        method, path = sys.argv[3:5]
        if not (root / FILES[0]).exists():
            setup(root)
        result = api(OptionsStore(root),method,path,json.loads(sys.stdin.read()) if method=='POST' else None)
        sys.stdout.buffer.write(json.dumps(result,ensure_ascii=False).encode('utf-8'))
    else:
        unittest.main()
