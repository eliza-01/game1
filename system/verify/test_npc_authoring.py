"""Quest/editor API integration against a temporary copy of the item fixture."""
import copy
from pathlib import Path
import json
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.quest_dialog_catalog import QuestDialogCatalog
from api import quest_dialogs as api


class NpcAuthoring(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.catalog = QuestDialogCatalog(Path(self.temp.name), lambda: {'groups': {'quests': {}}})
        path = self.catalog.path
        path.parent.mkdir(parents=True)
        path.write_bytes((ROOT / path.relative_to(self.temp.name)).read_bytes())
        self.base = self.catalog.read()
        # Isolated fixtures for multi-role and route scenarios; live Ron's retired quest is not required.
        self.base['roles']['ron'] = {'nameKey': 'quests.ron', 'dialog': 'test_ron'}
        self.base['dialogs']['test_ron'] = {'textKey': 'quests.ron_welcome', 'actions': []}
        self.base['quests']['greetings'] = {'titleKey': 'quests.greetings', 'objectiveKey': 'quests.visit_blacksmith'}
        for role_id in ('jimm','ron'):
            dialog = self.base['roles'][role_id]['dialog']
            self.base['dialogs'][dialog]['actions'] = [{'type':'open_shop','shopId':'village_blacksmith'}]
        self.catalog._persist(self.base)
        from services.item_catalog import MANIFEST
        projection = json.loads((ROOT / MANIFEST).read_text(encoding='utf-8'))
        # Keep the test stock independent of changes made by live catalog authors.
        projection['schemaVersion'] = 2
        projection['items'] = [row for row in projection['items'] if row['slug'] not in {'newbie_axe', 'gold'}]
        self.manifest = Path(self.temp.name) / MANIFEST
        self.manifest.write_text(json.dumps(projection), encoding='utf-8')
        self.deps = {'quest_dialogs': self.catalog}

    def write(self, route, **payload):
        return api.write('/api/quest-dialogs/' + route, lambda: {'revision': self.base['revision'], **payload}, self.deps)

    def test_model_and_persona_have_separate_canonical_keys(self):
        from localization.catalog import read_catalog
        self.catalog.localization = lambda: read_catalog(ROOT)
        p = self.catalog.root / 'assets/manifests/npc-spawns.json'
        p.write_bytes((ROOT / p.relative_to(self.catalog.root)).read_bytes())
        snapshot = self.catalog.snapshot()
        ident = next(k for k, v in snapshot['assignments'].items() if v == 'jimm')
        self.assertEqual(snapshot['npcIdentityPreview'][ident]['assetSlug'], 'warsmith')
        self.assertEqual(snapshot['texts']['actors.warsmith']['translations']['ru-ru'], 'Кузнец')
        role_key=self.base['roles']['jimm']['nameKey']
        self.assertEqual(snapshot['roles']['jimm']['nameKey'],role_key)
        self.assertNotEqual(role_key,'actors.warsmith')
        self.assertIn(role_key,snapshot['texts'])
        self.assertEqual(snapshot['texts']['quests.ron']['translations']['ru-ru'], 'Рон')

    def test_shop_and_section_icon_keys_are_presentation_only(self):
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        shop['iconKey'] = 'WeaponShop'
        shop['pages'][0]['iconKey'] = 'Forge'
        code, result = self.write('shop/save', shop=shop)
        self.assertEqual(code, 200, result)
        saved = self.catalog.read()
        self.assertEqual(saved['shops'][shop['id']], shop)
        self.assertEqual(saved['dialogs'], self.base['dialogs'])
        self.assertIn('Woodworking',result['shopIconGroups']['Shops'])
        shop['iconKey']='not_a_catalog_key'
        self.base=saved
        self.assertEqual(self.write('shop/save', shop=shop)[0],400)
        self.assertEqual(self.catalog.read(),saved)

    def test_edit_shop_roundtrip_revision_and_empty_draft_page(self):
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        same = self.catalog.path.read_bytes()
        self.assertEqual(self.write('shop/save', shop=shop)[0], 200)
        self.assertEqual(self.catalog.path.read_bytes(), same)
        shop['pages'][0]['title'] = 'Tools & gear'
        shop['pages'][0]['recipes'] = []
        status, saved = self.write('shop/save', shop=shop)
        self.assertEqual((status, saved['revision']), (200, self.base['revision'] + 1))
        self.assertEqual(self.catalog.read()['shops'][shop['id']], shop)
        self.assertEqual(self.write('shop/save', shop=shop)[0], 400)

    def test_shop_titles_stay_literal_and_bindings_do_not_add_label_keys(self):
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        shop['title'] = '   '
        self.assertEqual(self.write('shop/save', shop=shop)[0], 400)
        shop.update(id='another_shop', title=' Gear <custom> ')
        code, result = self.write('shop/save', shop=shop)
        self.assertEqual(code, 200)
        self.assertEqual(result['shops']['another_shop']['title'], ' Gear <custom> ')
        code, result = self.write('bindings/save', revision=result['revision'],
                                  bindings=[{'roleId':'ron', 'shopId':shop['id']}])
        self.assertEqual(code, 200)
        role = result['roles']['ron']
        self.assertEqual(result['dialogs'][role['dialog']]['actions'],
                         [{'shopId':'another_shop', 'type':'open_shop'}])

    def test_duplicate_ids_rejected_without_writing(self):
        for target in ('page', 'recipe'):
            with self.subTest(target=target):
                shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
                rows = shop['pages'] if target == 'page' else shop['pages'][0]['recipes']
                rows.append(copy.deepcopy(rows[0]))
                self.assertEqual(self.write('shop/save', shop=shop)[0], 400)
                self.assertEqual(self.catalog.read(), self.base)

    def test_role_fallback_and_shared_dialog_bindings_are_atomic(self):
        d = self.base
        role = d['roles']['jimm']
        role['actions'] = d['dialogs'][role['dialog']].pop('actions')
        d['roles']['other'] = copy.deepcopy(role)
        self.catalog._persist(d)
        view = api.read('/api/quest-dialogs', self.deps)[1]
        self.assertIn('other', view['shopBindings']['village_blacksmith']['roles'])
        self.assertIn('open_shop', view['capabilities'])
        before = self.catalog.path.read_bytes()
        self.assertEqual(self.write('bindings/save', bindings=[{'roleId':'jimm', 'shopId':None}])[0], 400)
        self.assertEqual(self.catalog.path.read_bytes(), before)
        both = [{'roleId':r, 'shopId':None} for r in ('jimm', 'other')]
        code, result = self.write('bindings/save', bindings=both)
        self.assertEqual(code, 200)
        self.assertNotIn('jimm', result['shopBindings']['village_blacksmith']['roles'])
        self.assertIn('ron', result['shopBindings']['village_blacksmith']['roles'])

    def test_missing_dialog_does_not_block_independent_binding(self):
        data = self.base
        data['roles']['broken'] = {'dialog': 'absent'}
        self.catalog._persist(data)
        code, result = self.write('bindings/save', bindings=[{'roleId':'jimm', 'shopId':None}])
        self.assertEqual(code, 200)
        self.assertNotIn('jimm', result['shopBindings']['village_blacksmith']['roles'])
        self.assertEqual(self.write('bindings/save', revision=result['revision'],
                                    bindings=[{'roleId':'broken', 'shopId':None}])[0], 400)

    def test_missing_shop_collection_does_not_invent_an_unbindable_shop(self):
        self.base.pop('shops', None)
        self.catalog._persist(self.base)
        snapshot = self.catalog.snapshot()
        self.assertEqual(snapshot['shops'], {})
        self.assertTrue(snapshot['shopPublication']['bindingIssues'])

    def test_shop_editor_retains_draft_refs_and_reports_ingredients(self):
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        draft = shop['pages'][0]['recipes'][0]
        draft['product']['slug'] = 'newbie_axe'
        draft['ingredients'][0]['slug'] = 'iron_ore'
        projection = json.loads(self.manifest.read_text(encoding='utf-8'))
        next(x for x in projection['items'] if x['slug'] == 'iron_ore')['retired'] = True
        self.manifest.write_text(json.dumps(projection), encoding='utf-8')
        code, result = self.write('shop/save', shop=shop)
        self.assertEqual(code, 200)
        report = result['shopPublication']
        self.assertTrue(report['shops'][shop['id']]['active'])
        self.assertNotIn('newbie_axe', [row['slug'] for row in report['items']])
        self.assertEqual(report['retiredSlugs'], ['iron_ore'])
        self.assertIn(('newbie_axe', 'product', 'not_registered'), {
            (row['slug'], row['field'], row['code']) for row in report['shops'][shop['id']]['issues']})
        self.assertIn(('iron_ore', 'ingredients[1]', 'retired'), {
            (row['slug'], row['field'], row['code']) for row in report['shops'][shop['id']]['issues']})
        self.assertEqual(self.catalog.read()['shops'][shop['id']], shop)

    def test_gold_on_both_sides_checks_registration_not_publication(self):
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        for page in shop['pages']:
            page['recipes'] = []
        recipes = [
            {'id': 'gold_for_ore', 'product': {'slug': 'gold', 'count': 3},
             'ingredients': [{'slug': 'iron_ore', 'count': 3}]},
            {'id': 'ore_for_gold', 'product': {'slug': 'iron_ore', 'count': 3},
             'ingredients': [{'slug': 'gold', 'count': 3}]},
        ]
        shop['pages'][1]['recipes'] = recipes
        status, snap = self.write('shop/save', shop=shop)
        self.assertEqual(status, 200)
        saved = self.catalog.read()
        self.assertEqual(saved['shops'][shop['id']]['pages'][1]['recipes'], recipes)

        def gold_issues(view):
            return {(r['field'], r['code']) for r in view['shops'][shop['id']]['issues']
                    if r['slug'] == 'gold'}

        view = snap['shopPublication']
        self.assertEqual(view['catalogMode'], 'registered')
        self.assertEqual(gold_issues(view), {('ingredients[1]', 'not_registered'),
                                             ('product', 'not_registered')})
        self.assertNotIn('gold', {r['slug'] for r in view['items']})

        from services.npc_shop_publication import publication_view, validate_runtime
        from services.item_catalog import ItemCatalog
        projection = ItemCatalog(self.catalog.root).load()
        with self.assertRaisesRegex(ValueError, 'gold [(]not a registered inventory item[)]'):
            validate_runtime(None, saved, projection)
        self.assertEqual(gold_issues(publication_view(saved, {**projection, 'schemaVersion': 1})),
                         {('ingredients[1]', 'not_published'), ('product', 'not_published')})

        projection['items'].append({'slug': 'gold', 'kind': 'currency', 'subtype': 'stack',
                                    'name': 'Gold', 'publishedRevision': None})
        view = publication_view(saved, projection)
        self.assertEqual(gold_issues(view), set())
        gold = next(row for row in view['items'] if row['slug'] == 'gold')
        self.assertEqual(gold['ownership'], 'stack')

    def test_validated_both_ownership_types_and_only_supported_catalog(self):
        from services.npc_shop_publication import publication_view
        with self.manifest.open(encoding='utf-8') as file:
            projection=json.load(file)
        projection['items'].extend([
            {'slug':'newbie_axe','kind':'tool','subtype':'equipment','name':'Axe'},
            {'slug':'gold','kind':'currency','subtype':'stack','name':'Gold'},
            {'slug':'locked_stack','kind':'material','subtype':'component','name':'Locked', 'marketProtected':True},
            {'slug':'quest_key','kind':'quest','subtype':'key','name':'Quest key'},
        ])
        shop=self.base['shops']['village_blacksmith']
        page=shop['pages'][0]
        page['recipes']=[
            {'id':'purchase','product':{'slug':'newbie_axe','count':1},
             'ingredients':[{'slug':'gold','count':2}]},
            {'id':'sell','product':{'slug':'gold','count':3},
             'ingredients':[{'slug':'newbie_axe','count':1}]},
            {'id':'protected','product':{'slug':'quest_key','count':1},
             'ingredients':[{'slug':'locked_stack','count':1}]},
            {'id':'invalid','product':{'slug':'wood','count':0},
             'ingredients':[{'slug':'gold','count':1000000},{'slug':'gold','count':1}]}
        ]
        view=publication_view(self.base,projection)
        issues=view['shops'][shop['id']]['issues']
        self.assertEqual({r['recipeId'] for r in issues}, {'protected','invalid'})
        self.assertEqual({r['code'] for r in issues}, {'shop_item_protected','invalid_quantity'})

    def test_existing_authored_recipe_metadata_survives_picker_edits(self):
        recipe = self.base['shops']['village_blacksmith']['pages'][1]['recipes'][0]
        recipe.update(title='Manual literal', titleKey='custom.draft', stock=2)
        self.catalog._persist(self.base)
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        for key in ('title','titleKey','stock'):
            shop['pages'][1]['recipes'][0].pop(key)
        shop['pages'][1]['recipes'][0]['product']['count'] = 2
        status, result = self.write('shop/save', shop=shop)
        self.assertEqual(status, 200)
        actual = result['shops'][shop['id']]['pages'][1]['recipes'][0]
        self.assertEqual((actual['title'],actual['titleKey'],actual['stock'],actual['product']['count']),
                         ('Manual literal','custom.draft',2,2))

    def test_missing_projection_does_not_block_authoring(self):
        self.manifest.unlink()
        code, snapshot = api.read('/api/quest-dialogs', self.deps)
        self.assertEqual(code, 200)
        self.assertFalse(snapshot['shopPublication']['available'])
        self.assertIn('greetings', snapshot['quests'])
        shop = copy.deepcopy(self.base['shops']['village_blacksmith'])
        shop['title'] = 'Saved while Items is unavailable'
        self.assertEqual(self.write('shop/save', shop=shop)[0], 200)

    def test_open_save_and_clear_route_through_api(self):
        with patch('services.quest_dialog_catalog.request_studio', return_value=True) as bridge:
            self.assertEqual(self.write('route/open', quest='greetings'), (200, {'opened':True}))
            self.assertEqual(bridge.call_args.args[0]['quest'], 'greetings')
        points = [[0, 0, 0], [1, 0, 0]]
        self.assertEqual(self.write('route/save', quest='greetings', points=points, path=points)[0], 200)
        self.base = self.catalog.read()
        self.assertEqual(self.base['quests']['greetings']['route']['path'], points)
        self.assertEqual(self.write('route/save', quest='greetings', points=[], path=[])[0], 200)
        self.assertNotIn('route', self.catalog.read()['quests']['greetings'])


if __name__ == '__main__':
    unittest.main()
