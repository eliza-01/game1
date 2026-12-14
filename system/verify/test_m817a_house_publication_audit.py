"""M817a: immutable audit identity survives rename, retirement, and slug reuse."""
from __future__ import annotations

from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, mock
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api.write_dispatch import dispatch_post
from location_asset_store import LocationAssetStore
from migrations.m817a_restore_location_audit_key import migrate, SOURCE
from real_estate.rig_features import feature_warnings
from real_estate.rig_publication_policy import publication_analysis, validate_visual_weights
from services.sqlite_asset_audit_importer import SqliteAssetAuditImporter
from services.location_publication_audit_keys import load_pins
from services.shared_asset_retirement import SharedAssetRetirement
from test_asset_audit_slug_rename_m245 import StrictAuditRepository
import test_m454_flora_migration_and_mesh_atlases as flora_fixtures
from test_m379_independent_house_carrier import authored
from real_estate.store import RealEstateStore


class HousePublicationAuditM817a(TestCase):
    def setUp(self):
        work = TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.loc = LocationAssetStore(self.root)
        self.repo = StrictAuditRepository()
        self.audit = SqliteAssetAuditImporter(self.root, self.repo)

    def legacy_row(self):
        with self.loc.connect() as db:
            db.execute(f'INSERT INTO {SOURCE} (id,consumer_type,consumer_id,source_sha256,image_asset_id,imported_at) VALUES (?,?,?,?,?,?)',
                       (1,'location_asset','christmas_tree_01',
                        '9de5d31b2ae82633f6f91ee9705040c4fd5c03d579424189faa9bafe03ce6386',
                        '130407188742566',1792752628.7266))
            db.execute('INSERT INTO location_asset_slug_aliases VALUES (?,?,?)',
                       ('christmas_tree','christmas_tree_01',1794091628.8280044))

    def test_exact_repair_unblocks_real_house_retirement_api(self):
        self.legacy_row()
        self.audit.sync_all()
        before = dict(self.repo.events)
        # Reproduce M803d before the fix: atlas survives, alias is removed.
        with self.loc.connect() as db:
            db.execute('DELETE FROM location_asset_slug_aliases')
        estate = RealEstateStore(self.root, location_assets=self.loc)
        source = self.root / 'house_level1_01.fbx'
        source.write_bytes(b'FBX fixture')
        with mock.patch('real_estate.store.inspect', return_value=authored()):
            house = estate.register({'sourcePath': str(source), 'houseType':'house',
                'level':1,'variant':'01','textures':{},'textureReferences':{}})
        service = SharedAssetRetirement(estate, self.loc)
        body = {'kind':'estate','slug':house['slug'],'mode':'preserve',
                'token':service.plan('estate',house['slug'])['token']}
        deps = {'real_estate':estate,'location_assets':self.loc,'asset_replacement_audit':self.audit}
        status, _ = dispatch_post('/api/asset-retirement/execute', lambda:body,deps)
        self.assertEqual(status,503)
        self.assertIsNotNone(estate.get(house['slug']))
        result = migrate(self.root)
        self.assertEqual(result['status'],'restored')
        self.assertTrue((self.root/result['backup']).is_file())
        self.assertEqual(migrate(self.root)['status'],'already restored')
        self.audit.sync_all()
        self.assertEqual(self.repo.events,before)
        self.assertEqual(self.loc.snapshot()['aliases'],{})
        status, response = dispatch_post('/api/asset-retirement/execute',lambda:body,deps)
        self.assertEqual(status,200,response)
        self.assertIsNone(estate.get(house['slug']))
        self.assertTrue(source.is_file())

    def test_future_retirement_and_reused_slug_do_not_rebind_historical_row(self):
        self.legacy_row()
        flora_fixtures.FloraM454.add_asset(self.loc,'christmas_tree_01','tree')
        self.audit.sync_all()
        before = dict(self.repo.events)
        self.loc.delete('christmas_tree_01')
        with self.loc.connect() as db:
            db.execute('DELETE FROM location_asset_slug_aliases')
        self.audit.sync_all()
        self.assertEqual(self.repo.events,before)
        flora_fixtures.FloraM454.add_asset(self.loc,'christmas_tree_01','tree')
        item = self.loc.get('christmas_tree_01')
        self.loc.rename_identity('christmas_tree_01',{'slug':'new_tree','nameEn':'New Tree',
            'category':'tree','destructible':False,'expectedRevision':item['revision']})
        self.audit.sync_all()
        self.assertEqual({key:self.repo.events[key] for key in before},before)
        with self.loc.connect() as db:
            pin=load_pins(db,SOURCE)[1]
            self.assertEqual(pin['original_slug'],'christmas_tree')
            self.assertEqual(pin['current_slug'],'new_tree')
            db.execute(f"UPDATE {SOURCE} SET consumer_id='different_tree' WHERE id=1")
        with self.assertRaisesRegex(ValueError,'provenance mismatch'):
            self.audit.sync_all()

    def test_repair_refuses_unreviewed_data(self):
        self.legacy_row()
        with self.loc.connect() as db:
            db.execute(f"UPDATE {SOURCE} SET image_asset_id='999' WHERE id=1")
        with self.assertRaisesRegex(ValueError,'differs from reviewed snapshot'):
            migrate(self.root)
        with self.loc.connect() as db:
            self.assertEqual(load_pins(db,SOURCE),{})

    def test_invalid_visual_weights_are_reported_early_and_remain_blocking(self):
        source=authored()
        house=source['meshes'][0]
        house.update(name='house',armature='house_armature',
                     bones=source['meshes'][-1]['bones'],influencedBones=['chimney_01_socket'])
        policy=publication_analysis(source)
        warning=next(w for w in feature_warnings(policy) if w['code']=='invalid_visual_weights')
        self.assertIn('Weighted bones: chimney_01_socket',warning['message'])
        with self.assertRaisesRegex(ValueError,'Weighted bones: chimney_01_socket'):
            validate_visual_weights(policy)
        house['influencedBones']=[]
        corrected=publication_analysis(source)
        validate_visual_weights(corrected)
        self.assertEqual(corrected['meshes'][0]['publicationBones'],[])
        self.assertIn('chimney_01_socket',[b['name'] for b in corrected['carrierBones']])
