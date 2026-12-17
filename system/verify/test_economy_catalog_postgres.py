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


@unittest.skipUnless(os.environ.get('GAME1_TEST_ECONOMY'), 'PostgreSQL integration is opt-in')
class EconomyCatalogPostgres(unittest.TestCase):
    def setUp(self):
        import psycopg
        from psycopg import sql
        from psycopg.rows import dict_row

        schema = sql.Identifier('economy_test_' + uuid.uuid4().hex)

        def raw_connect():
            return psycopg.connect(
                host='127.0.0.1', port=43824, dbname='game1_economy',
                user='game1_economy',
                password=os.environ.get('GAME1_ECONOMY_PASSWORD', 'game1_local_economy'),
                connect_timeout=3, row_factory=dict_row,
            )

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
        config.write_text(json.dumps({'weapons': [{'id': 'weapon_001', 'type': 'sword'}]}))
        model = dict(slug='fixture_blade', weapon_type='sword', model_asset_id='123',
                     moderation_state='Approved', model_sha256='fixture', model_published_sha256='fixture')
        self.catalog = EconomyCatalog(self.root, SimpleNamespace(list=lambda: [model]))
        self.catalog.database.migrations = ROOT / 'system/control-center/migrations/economy_postgres'
        self.catalog.database.connect = connect
        self.catalog.initialize()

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
