"""Catalog lifecycle against an isolated schema in a local PostgreSQL database."""
import json
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.economy_catalog import EconomyCatalog
from services.economy_inventory import EconomyInventory
from api.economy_runtime import dispatch
from services import item_catalog


@unittest.skipUnless(os.environ.get('GAME1_TEST_ECONOMY_DSN'), 'Set GAME1_TEST_ECONOMY_DSN to an isolated test PostgreSQL')
class EconomyCatalogPostgres(unittest.TestCase):
    def setUp(self):
        import psycopg
        from psycopg import sql
        from psycopg.rows import dict_row

        schema = sql.Identifier('economy_test_' + uuid.uuid4().hex)

        def raw_connect():
            return psycopg.connect(os.environ['GAME1_TEST_ECONOMY_DSN'], connect_timeout=3,
                                   row_factory=dict_row)

        def remove_schema():
            with raw_connect() as db:
                db.execute(sql.SQL('DROP SCHEMA {} CASCADE').format(schema))

        def connect():
            db = raw_connect()
            db.execute(sql.SQL('SET search_path TO {}').format(schema))
            db.commit()
            return db

        with raw_connect() as db:
            db.execute(sql.SQL('CREATE SCHEMA {}').format(schema))
        self.addCleanup(remove_schema)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        manifest = self.root / item_catalog.MANIFEST
        manifest.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / item_catalog.MANIFEST, manifest)
        config = self.root / 'config/balance/gameplay.json'
        config.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / 'config/balance/gameplay.json', config)
        registry = self.root / 'src/shared/balance/BalanceRegistry.luau'
        registry.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / 'src/shared/balance/BalanceRegistry.luau', registry)
        model = dict(slug='fixture_blade', weapon_type='sword', model_asset_id='123',
                     moderation_state='Approved', model_sha256='fixture', model_published_sha256='fixture')
        self.catalog = EconomyCatalog(self.root, SimpleNamespace(list=lambda: [model]))
        migrations = ROOT / 'system/control-center/migrations/economy_postgres'
        self.catalog.database.migrations = migrations
        if self._testMethodName in ('test_icon_batch_is_idempotent_and_draft_only', 'test_gold_wallet_registration'):
            # Both tests exercise individual upgrades, not the latest fresh schema.
            without_wallet = self.root / 'before-wallet-migrations'
            without_wallet.mkdir()
            for legacy in migrations.glob('00[1-7]_*.sql'):
                shutil.copyfile(legacy, without_wallet / legacy.name)
            self.catalog.database.migrations = without_wallet
        self.catalog.database.connect = connect
        self.catalog.initialize()
        self.catalog.database.migrations = migrations

    def test_armor_item_set_purchase_and_independent_ownership(self):
        target=self.root/'assets/manifests/armor-equipment.json'
        shutil.copyfile(ROOT/'assets/manifests/armor-equipment.json',target)
        snapshot=self.catalog.snapshot()
        armor=next(r for r in snapshot['items'] if r['slug']=='armor_solar_aegis')
        self.assertEqual((armor['kind'],armor['maxStack'],armor['modelSlug']),('armor',1,'solar_aegis'))
        self.assertTrue(snapshot['options']['armorSets']['solar_aegis']['archetypes']['human_male'])
        self.assertEqual(snapshot['options']['profileKinds'][armor['balanceId']],'armor')
        with self.catalog.database.connect() as db:
            profile=db.execute('SELECT * FROM economy_armor_balance_profiles WHERE balance_id=%s',(armor['balanceId'],)).fetchone()
            self.assertEqual(profile['name'],'Solar Aegis');self.assertEqual(profile['hp'],armor['balance']['hp'])
        owner=(str(uuid.uuid4()),12345);guarded=set()
        inventory=EconomyInventory(self.catalog.database,capacity=4,protection=lambda db,character:guarded)
        wood=next(r['id'] for r in snapshot['items'] if r['slug']=='wood')
        op=lambda:str(uuid.uuid4())
        self.assertTrue(inventory.adjust(op(),'test',*owner,{}, {wood:2})['ok'])
        self.assertTrue(inventory.purchase(op(),*owner,{wood:2},{armor['id']:2})['ok'])
        owned=inventory.snapshot(*owner)['items'];self.assertEqual(len(owned),2)
        self.assertEqual(len({r['instanceId'] for r in owned}),2)
        self.assertTrue(all(r['quantity']==1 and r['itemId']==armor['id'] for r in owned))
        guarded.update(r['instanceId'] for r in owned)
        self.assertEqual(inventory.purchase(op(),*owner,{armor['id']:1},{wood:1})['error'],'owned_items_locked')
        self.assertEqual(inventory.snapshot(*owner)['items'],owned)
        self.catalog.verify()
        # Exercise the real Database write handler, only against the isolated source and SQL schema.
        from unittest.mock import patch
        from api import balance as balance_api
        from services import game_balance
        from copy import deepcopy
        deps={'items':self.catalog}
        for domain in ('weapons','monsters'):
            entries=json.loads((ROOT/'assets/manifests'/f'{domain}.json').read_text(encoding='utf8'))['items']
            deps[domain]=SimpleNamespace(snapshot=lambda entries=entries:{'items':entries})
        with patch.object(game_balance,'SOURCE',self.root/'config/balance/gameplay.json'), patch.object(game_balance,'OUTPUT',self.root/'src/shared/balance/BalanceRegistry.luau'):
            old=game_balance.load();draft=deepcopy(old)
            row=next(r for r in draft['armor'] if r['id']==armor['balanceId']);row['hp']=77
            result=balance_api.write('/api/balance',lambda:{'balance':draft,'revision':game_balance.digest(old)},deps)
            self.assertEqual(result[0],200,result)
            self.assertEqual(next(r['hp'] for r in game_balance.load()['armor'] if r['id']==row['id']),77)
            with self.catalog.database.connect() as db:
                self.assertEqual(db.execute('SELECT hp FROM economy_armor_balance_profiles WHERE balance_id=%s',(row['id'],)).fetchone()['hp'],77)

    def test_draft_publish_and_retire(self):
        seed = item_catalog.ItemCatalog(self.root).load()['items'][0]
        item = {key: value for key, value in seed.items() if key != 'id'}
        item.update(slug='fixture_sword', kind='weapon', subtype='equipment',
                    maxStack=1, modelSlug='fixture_blade', balanceId='weapon_001')
        before = self.catalog.snapshot()
        draft = self.catalog.save(dict(revision=before['revision'], id=None, item=item))
        item_id = draft['savedId']
        self.assertEqual(draft['items'][-1]['sku'], 'WPN-000001')
        material = {key: value for key, value in seed.items() if key != 'id'}
        material['slug'] = 'fixture_extra_material'
        extra = self.catalog.save(dict(revision=draft['revision'], id=None, item=material))
        existing_materials = sum(row['kind'] == 'material' for row in before['items'])
        self.assertEqual(extra['items'][-1]['sku'], f'MAT-{existing_materials + 1:06d}')
        self.assertNotIn('fixture_sword', (self.root / item_catalog.RUNTIME).read_text())
        self.catalog.verify()
        with self.assertRaisesRegex(ValueError, 'Catalog changed'):
            self.catalog.publish(dict(revision=before['revision'], id=item_id))
        published = self.catalog.publish(dict(revision=extra['revision'], id=item_id))
        self.catalog.verify()
        exported = item_catalog.ItemCatalog(self.root).load()['items'][-1]
        self.assertEqual(exported['id'], item_id)
        self.assertEqual(exported['balanceId'], 'weapon_001')
        revised = self.catalog.save(dict(revision=published['revision'], id=item_id,
                                         item=dict(item, modelSlug='draft_model')))
        self.assertEqual(next(row for row in revised['items'] if row['id'] == item_id)['publishedModelSlug'], 'fixture_blade')
        self.assertEqual(next(row for row in revised['items'] if row['id'] == item_id)['modelSlug'], 'draft_model')
        retired = self.catalog.retire(dict(revision=revised['revision'], id=item_id))
        self.assertTrue(next(row for row in retired['items'] if row['id'] == item_id)['retired'])
        self.assertTrue(next(row for row in item_catalog.ItemCatalog(self.root).load()['items'] if row['id'] == item_id)['retired'])
        self.catalog.initialize()
        self.assertEqual(self.catalog.snapshot()['revision'], retired['revision'])

    def test_usable_revisions_need_effect_and_never_leak_drafts(self):
        seed = item_catalog.ItemCatalog(self.root).load()['items'][0]
        item = {key: value for key, value in seed.items() if key != 'id'}
        item.update(slug='fixture_food', iconKey='soup', use={'effect':'pending'})
        draft = self.catalog.save(dict(revision=self.catalog.snapshot()['revision'], id=None, item=item))
        item_id = draft['savedId']
        pending = next(row for row in draft['items'] if row['id'] == item_id)
        self.assertEqual(pending['use'], {'effect':'pending'})
        self.assertNotIn('fixture_food', (self.root / item_catalog.RUNTIME).read_text())
        with self.assertRaisesRegex(ValueError, 'effect before'):
            self.catalog.publish(dict(revision=draft['revision'], id=item_id))
        for bad in (0, 10001, True, 2.0):
            with self.assertRaisesRegex(ValueError, 'HP restored'):
                item_catalog.normalize(dict(item, use={'effect':'restore_hp', 'amount':bad}))
        draft = self.catalog.save(dict(revision=draft['revision'], id=item_id,
                                       item=dict(item, use={'effect':'restore_hp', 'amount':13})))
        published = self.catalog.publish(dict(revision=draft['revision'], id=item_id))
        projected = next(row for row in item_catalog.ItemCatalog(self.root).load()['items'] if row['id'] == item_id)
        self.assertEqual(projected['use'], {'effect':'restore_hp','amount':13})
        self.catalog.verify()
        revised = self.catalog.save(dict(revision=published['revision'], id=item_id, item=item))
        self.assertEqual(revised['items'][-1]['use'], {'effect':'pending'})
        self.assertEqual(item_catalog.ItemCatalog(self.root).load()['items'][-1], projected)
        self.catalog.verify()

    def test_icon_batch_is_idempotent_and_draft_only(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location('register', ROOT / 'system/tools/register_item_atlas_drafts.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        rows = module.candidates(ROOT)
        prior = (self.root / item_catalog.MANIFEST).read_bytes()
        plan = module.register(self.catalog, rows)
        self.assertEqual(len(plan['add']), 19)
        self.assertEqual(sum(row['usable'] for row in plan['add']), 7)
        with self.assertRaisesRegex(ValueError, 'no longer matches'):
            module.register(self.catalog, rows, 'changed', self.root / 'not-created.json')
        self.assertFalse((self.root / 'not-created.json').exists())
        # Exercise the real upgrade from an initialized economy at migration 006.
        # setUp isolates this schema in a disposable PostgreSQL cluster.
        with self.catalog.database.connect() as db:
            db.execute('DROP TRIGGER economy_published_item_use_effect ON economy_items')
            db.execute('DROP FUNCTION economy_require_published_item_use_effect()')
            db.execute('DROP TABLE economy_item_use_revisions')
            db.execute("DELETE FROM economy_schema_versions WHERE name = '007_item_use.sql'")
        applied = module.register(self.catalog, rows, plan['fingerprint'], self.root / 'backup.json')
        self.assertEqual(len(applied['created']), 19)
        self.assertEqual(applied['finalRevision'], plan['revision'] + 1)
        repeated = module.register(self.catalog, rows)
        self.assertEqual(repeated['add'], [])
        self.assertEqual(len(repeated['present']), 19)
        reiterate = module.register(self.catalog, rows, repeated['fingerprint'], self.root / 'not-needed.json')
        self.assertEqual(reiterate['created'], [])
        self.assertFalse((self.root / 'not-needed.json').exists())
        with self.catalog.database.connect() as db:
            seen = db.execute("SELECT count(*) n FROM economy_schema_versions WHERE name = '007_item_use.sql'").fetchone()
            self.assertEqual(seen['n'], 1)
        self.assertEqual((self.root / item_catalog.MANIFEST).read_bytes(), prior)
        self.catalog.verify()

    def test_items_editor_usable_roundtrip(self):
        try:
            from playwright.sync_api import sync_playwright, expect
        except ImportError:
            self.skipTest('Playwright unavailable')
        chromium = os.environ.get('GAME1_TEST_CHROMIUM')
        if not chromium or not Path(chromium).is_file():
            self.skipTest('Set GAME1_TEST_CHROMIUM to a test browser executable')
        from urllib.parse import urlparse
        from api import items as api
        static = ROOT / 'system/control-center/static'
        source = (static/'index.html').read_text(encoding='utf-8')
        import re
        markup = re.sub(r'<script\b[^>]*>[\s\S]*?</script>|<link\b[^>]*>', '', source)
        with sync_playwright() as pw:
            browser = pw.chromium.launch(executable_path=chromium, args=['--no-sandbox'])
            page = browser.new_page(viewport={'width': 1400, 'height': 850})
            errors = []
            page.on('pageerror', lambda error: errors.append(str(error)))
            page.on('dialog', lambda dialog: dialog.accept())
            page.set_default_timeout(5000)
            def transport(route):
                request = route.request
                parsed = urlparse(request.url)
                if parsed.path == '/':
                    return route.fulfill(content_type='text/html', body=markup)
                if request.method == 'POST':
                    status, payload = api.write(parsed.path, lambda: request.post_data_json, {'items':self.catalog})
                else:
                    status, payload = api.read(parsed, {'items':self.catalog})
                route.fulfill(status=status, json=payload)
            page.route('http://game1.test/**', transport)
            page.goto('http://game1.test/')
            page.locator('#items-view').evaluate('(node) => {node.hidden = false; node.removeAttribute("style")}')
            page.add_style_tag(path=str(static/'items.css'))
            page.add_script_tag(content='window.request = async (url,o) => { const r = await fetch(url,o); const d = await r.json(); if (!r.ok) throw Error(d.error); return d; }')
            page.add_script_tag(path=str(static/'items.js'))
            page.evaluate('game1ItemsLoad()')
            page.locator('#items-new').click()
            page.locator('input[name=slug]').fill('fixture_soup')
            page.locator('input[name=name]').fill('Fixture Soup')
            page.locator('select[name=iconKey]').select_option('soup')
            page.get_by_label('Usable', exact=True).check()
            expect(page.locator('input[name=restoreHp]')).to_be_visible()
            with page.expect_response('**/api/items') as response:
                page.locator('#items-save').click()
            self.assertTrue(response.value.ok)
            expect(page.locator('#items-rows').get_by_text('Effect pending')).to_be_visible()
            expect(page.locator('#items-publish')).to_be_disabled()
            page.locator('input[name=restoreHp]').fill('13')
            with page.expect_response('**/api/items') as response:
                page.locator('#items-save').click()
            self.assertTrue(response.value.ok)
            expect(page.locator('#items-publish')).to_be_enabled()
            with page.expect_response('**/api/items/publish') as response:
                page.locator('#items-publish').click()
            self.assertTrue(response.value.ok)
            expect(page.locator('#items-rows').get_by_text('Restore HP', exact=True)).to_be_visible()
            self.assertEqual(self.catalog.snapshot()['items'][-1]['use'], {'effect':'restore_hp', 'amount':13})
            self.assertEqual(errors, [])
            browser.close()

    def test_gold_wallet_registration(self):
        import importlib.util
        from localization.postgres_catalog import LocalizationCatalog
        from services.gameplay_icon_library import DEFAULTS
        spec = importlib.util.spec_from_file_location('wallet', ROOT / 'system/tools/register_gold_draft.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        manifest = self.root / 'assets/manifests/game-localization.json'
        from localization.catalog import read_catalog
        seeds = read_catalog(ROOT)
        seeds['groups']['items'].pop('items.gold', None)
        manifest.write_text(json.dumps(seeds, ensure_ascii=False), encoding='utf-8')
        store = LocalizationCatalog(self.root)
        store.database = self.catalog.database
        # The existing 007 schema already includes verified localization tables.
        store.database.migrations = self.root / 'before-wallet-migrations'
        store.initialize()
        store.database.migrations = ROOT / 'system/control-center/migrations/economy_postgres'
        prior = (self.root / item_catalog.MANIFEST).read_bytes()
        plan = module.register(self.catalog, store)
        self.assertTrue(plan['register'])
        self.assertTrue(plan['addTranslation'])
        self.assertEqual(DEFAULTS['Coins'], 'badge.coins')
        saved = module.register(self.catalog, store, plan['fingerprint'], self.root / 'wallet-backup.json')
        gold = next(row for row in self.catalog.snapshot()['items'] if row['slug'] == 'gold')
        self.assertEqual((gold['id'], gold['sku'], gold['kind'], gold['subtype'], gold['iconKey']),
                         (saved['itemId'], 'CUR-000001','currency','wallet','Coins'))
        self.assertFalse(any(gold['permissions'].values()))
        self.assertIsNone(gold['publishedRevision'])
        repeated = module.register(self.catalog, store)
        self.assertFalse(repeated['register'])
        self.assertFalse(repeated['addTranslation'])
        self.assertIsNone(repeated['migration'])
        self.assertEqual(module.register(self.catalog, store, repeated['fingerprint'],
                                        self.root / 'not-needed.json')['itemId'], gold['id'])
        self.assertFalse((self.root / 'not-needed.json').exists())
        self.assertEqual(module.project_localization(store), 'items.gold projected')
        self.assertEqual(module.project_localization(store), 'current')
        self.assertEqual(store.snapshot()['groups']['items']['items.gold'], module.TEXT)
        store.verify()
        with self.assertRaisesRegex(ValueError, 'reference-only'):
            self.catalog.publish(dict(revision=saved['finalRevision'], id=gold['id']))
        # Emulate an older process trying to update the publication pointer directly.
        with self.assertRaisesRegex(Exception, 'reference-only'):
            with self.catalog.database.connect() as db:
                db.execute('UPDATE economy_items SET published_revision=draft_revision WHERE item_id=%s', (gold['id'],))
        inventory = EconomyInventory(self.catalog.database, capacity=2)
        owner = ('legacy', 25)
        self.assertEqual(inventory.adjust(str(uuid.uuid4()), 'test', *owner, {}, {gold['id']:1}),
                         {'ok':False,'error':'unknown_item'})
        self.assertEqual(inventory.snapshot(*owner), {'revision':0,'items':[]})
        self.assertEqual((self.root / item_catalog.MANIFEST).read_bytes(), prior)
        self.catalog.verify()

    def test_invalid_visual_stays_draft(self):
        seed = item_catalog.ItemCatalog(self.root).load()['items'][0]
        item = {key: value for key, value in seed.items() if key != 'id'}
        item.update(slug='fixture_bad_sword', kind='weapon', subtype='equipment',
                    maxStack=1, modelSlug='missing', balanceId='weapon_001')
        draft = self.catalog.save(dict(revision=self.catalog.snapshot()['revision'], id=None, item=item))
        with self.assertRaisesRegex(ValueError, 'approved'):
            self.catalog.publish(dict(revision=draft['revision'], id=draft['savedId']))
        self.catalog.verify()
        self.assertNotIn('fixture_bad_sword', (self.root / item_catalog.RUNTIME).read_text())

    def test_studio_snapshot_uses_durable_owned_rows(self):
        from services.economy_inventory import EconomyInventory
        from api.economy_runtime import PREFIX, dispatch
        snapshot = self.catalog.snapshot()
        template = dict(slug='fixture_owned_blade', name='Owned Blade', description='', kind='weapon',
                        subtype='equipment', iconKey='', weightGrams=1, referencePrice=0, maxStack=1,
                        modelSlug='fixture_blade', balanceId='weapon_001',
                        permissions={flag:True for flag in item_catalog.FLAGS})
        draft = self.catalog.save(dict(revision=snapshot['revision'], id=None, item=template))
        item_id = draft['savedId']
        self.catalog.publish(dict(revision=draft['revision'], id=item_id))
        character = str(uuid.uuid4())
        owner = {'characterId': character, 'accountId': 12}
        inventory = EconomyInventory(self.catalog.database, capacity=30)
        status, initial = dispatch(PREFIX + 'inventory', owner, inventory)
        self.assertEqual((status, initial), (200, {'revision':0,'items':[]}))
        operation = {'operationId':str(uuid.uuid4()), 'source':'fixture:studio-owned', 'owner':owner,
                     'take':[], 'give':[{'itemId':item_id,'quantity':2},{'itemId':1,'quantity':5}]}
        _, first = dispatch(PREFIX + 'adjust', operation, inventory)
        self.assertTrue(first['ok'])
        _, again = dispatch(PREFIX + 'adjust', operation, inventory)
        self.assertEqual(first, again)
        reopened = EconomyInventory(self.catalog.database, capacity=30)
        status, loaded = dispatch(PREFIX + 'inventory', owner, reopened)
        self.assertEqual((status, loaded),(200, first['inventories'][character]))
        self.assertEqual(loaded['revision'], 1)
        materials = [row for row in loaded['items'] if row['itemId'] == 1]
        gear = [row for row in loaded['items'] if row['itemId'] == item_id]
        self.assertEqual([(row['quantity'], row['instanceId']) for row in materials],[(5,None)])
        self.assertEqual(len({row['instanceId'] for row in gear}), 2)
        self.assertEqual([row['quantity'] for row in gear], [1,1])
        denied_status, denied = dispatch(PREFIX + 'inventory', dict(owner, accountId=99), reopened)
        self.assertEqual((denied_status, denied), (403, {'error':'owner_mismatch'}))
        # Optional handoff to the Studio Luau mock, only from this isolated schema.
        target = os.environ.get('GAME1_TEST_OWNED_FIXTURE')
        if target:
            Path(target).write_text(json.dumps({'snapshot':loaded,'gearId':item_id,'owner':owner}),encoding='utf-8')

    def test_npc_buy_consumes_all_ingredients_and_creates_one_owned_axe(self):
        catalog = self.catalog
        fixture = dict(slug='fixture_shop_axe', name='Shop Axe', description='', kind='tool',
                       subtype='equipment', iconKey='newbie_axe', maxStack=1, weightGrams=0,
                       referencePrice=0, modelSlug='fixture_blade', balanceId='',
                       permissions=dict.fromkeys(item_catalog.FLAGS, False))
        draft = catalog.save(dict(revision=catalog.snapshot()['revision'], id=None, item=fixture))
        axe = draft['savedId']
        owner = {'characterId':str(uuid.uuid4()), 'accountId':23}
        stock = EconomyInventory(catalog.database, capacity=3)
        materials = {2:2, 3:2, 4:2}
        stock.adjust(str(uuid.uuid4()), 'test', *owner.values(), {}, materials)
        def buy(operation):
            return dispatch('/api/economy/runtime/adjust', {
                'owner':owner,'operationId':operation,'source':'npc-shop',
                'take':[{'itemId':key,'quantity':1} for key in materials],
                'give':[{'itemId':axe,'quantity':1}],
            }, stock)[1]
        before = stock.snapshot(*owner.values())
        self.assertEqual(buy(str(uuid.uuid4()))['error'], 'unknown_item')
        self.assertEqual(stock.snapshot(*owner.values()), before)
        catalog.publish(dict(revision=draft['revision'],id=axe))
        self.assertEqual(buy(str(uuid.uuid4()))['error'], 'inventory_full')
        self.assertEqual(stock.snapshot(*owner.values()), before)
        stock.adjust(str(uuid.uuid4()), 'test', *owner.values(), {3:1}, {})
        repeat = str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            first, second = list(pool.map(lambda _:buy(repeat), range(2)))
        self.assertTrue(first['ok'])
        self.assertEqual(first, second)
        after = EconomyInventory(catalog.database, capacity=3).snapshot(*owner.values())
        self.assertEqual([(r['itemId'],r['quantity']) for r in after['items'] if r['itemId']!=axe],[(2,1),(4,1)])
        gear = next(r for r in after['items'] if r['itemId']==axe)
        self.assertEqual(gear['quantity'], 1)
        self.assertTrue(uuid.UUID(gear['instanceId']))
        self.assertEqual(buy(str(uuid.uuid4()))['error'], 'insufficient_items')
        self.assertEqual(stock.snapshot(*owner.values()), after)
        catalog.retire(dict(revision=catalog.snapshot()['revision'],id=axe))
        self.assertEqual(buy(str(uuid.uuid4()))['error'], 'item_retired')
        self.assertEqual(stock.snapshot(*owner.values()), after)

    def test_inventory_replay_exchange_and_rollback(self):
        service = EconomyInventory(self.catalog.database, capacity=1)
        first, second = ('legacy', 11), ('legacy', 12)
        operation = str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(lambda _: service.adjust(operation, 'test', *first, {}, {1: 5}), range(4)))
        self.assertTrue(all(result == results[0] for result in results))
        with self.assertRaisesRegex(ValueError, 'operation_conflict'):
            service.adjust(operation, 'test', *first, {}, {1: 6})
        self.assertEqual(service.snapshot(*first)['items'][0]['quantity'], 5)
        self.assertTrue(service.adjust(str(uuid.uuid4()), 'test', *second, {}, {2: 5})['ok'])
        blocked = service.exchange(str(uuid.uuid4()), 'test', first, second, {1: 5}, {2: 4})
        self.assertEqual(blocked, {'ok': False, 'error': 'inventory_full'})
        self.assertEqual(service.snapshot(*first)['items'][0]['itemId'], 1)
        self.assertEqual(service.snapshot(*second)['items'][0]['quantity'], 5)
        self.assertTrue(service.exchange(str(uuid.uuid4()), 'test', first, second, {1: 5}, {2: 5})['ok'])
        self.assertEqual(service.snapshot(*first)['items'][0]['itemId'], 2)
        self.assertEqual(service.snapshot(*second)['items'][0]['itemId'], 1)

    def test_unique_instance_transfer_and_reopen(self):
        seed = item_catalog.ItemCatalog(self.root).load()['items'][0]
        item = {key: value for key, value in seed.items() if key != 'id'}
        item.update(slug='fixture_equipment', kind='weapon', subtype='equipment',
                    maxStack=1, modelSlug='fixture_blade', balanceId='weapon_001')
        draft = self.catalog.save(dict(revision=self.catalog.snapshot()['revision'], id=None, item=item))
        item_id = draft['savedId']
        self.catalog.publish(dict(revision=draft['revision'], id=item_id))
        service = EconomyInventory(self.catalog.database, capacity=2)
        first, second = (str(uuid.uuid4()), 11), (str(uuid.uuid4()), 12)
        self.assertTrue(service.adjust(str(uuid.uuid4()), 'test', *first, {}, {item_id: 1})['ok'])
        instance = service.snapshot(*first)['items'][0]['instanceId']
        request = str(uuid.uuid4())
        self.assertTrue(service.transfer_instance(request, 'test', first, second, instance)['ok'])
        reopened = EconomyInventory(self.catalog.database, capacity=2)
        self.assertEqual(reopened.snapshot(*second)['items'][0]['instanceId'], instance)
        self.assertEqual(reopened.snapshot(*first)['items'], [])
        self.assertTrue(reopened.transfer_instance(request, 'test', first, second, instance)['ok'])
        self.assertEqual(reopened.transfer_instance(str(uuid.uuid4()), 'test', first, second, instance),
                         {'ok': False, 'error': 'instance_not_owned'})
        with self.assertRaisesRegex(ValueError, 'owner_mismatch'):
            reopened.snapshot(second[0], first[1])

    def test_game_server_route_and_competing_debits(self):
        service = EconomyInventory(self.catalog.database, capacity=2)
        owner = {'characterId': str(uuid.uuid4()), 'accountId': 11}
        payload = {'operationId': str(uuid.uuid4()), 'source': 'gathering:tree', 'owner': owner,
                   'take': [], 'give': [{'itemId': 1, 'quantity': 5}]}
        status, result = dispatch('/api/economy/runtime/adjust', payload, service)
        self.assertEqual(status, 200)
        self.assertTrue(result['ok'])
        duplicates = dict(payload, give=payload['give'] * 2)
        with self.assertRaisesRegex(ValueError, 'duplicate'):
            dispatch('/api/economy/runtime/adjust', duplicates, service)
        def spend(_):
            operation = dict(payload, operationId=str(uuid.uuid4()), source='crafting:test',
                             take=[{'itemId': 1, 'quantity': 4}], give=[])
            return dispatch('/api/economy/runtime/adjust', operation, service)[1]['ok']
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(spend, range(2))), [False, True])
        _, snapshot = dispatch('/api/economy/runtime/inventory', owner, service)
        self.assertEqual(snapshot['revision'], 2)
        self.assertEqual(snapshot['items'][0]['quantity'], 1)
