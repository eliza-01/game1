"""M676: approval round trip, audit boundaries and Studio staging contract."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from test_location_place_registry_m240 import FakeAssets
from test_m675_place_registry_transform_sync import transformed_row
from services.place_registry.coordinator import LocationPlaceRegistry
from services.place_registry.revisions import PlaceRevisionStore
from services.studio_place_registry_bridge import run_place_registry_bridge
from services.place_registry.catalog import build_catalog

ROOT=Path(__file__).resolve().parents[2]

class CollisionApproval(TestCase):
    def test_warning_is_not_mutation_and_same_scan_can_accept(self):
        calls=[]
        def studio(**kwargs):
            calls.append(kwargs)
            if kwargs['phase']=='scan':
                return {'catalogDigest':kwargs['catalog']['digest'],'scanToken':'a'*32,'inventory':[],
                    'scan':{'schemaVersion':1,'placeId':47,'placements':[transformed_row()],'warnings':[]}}
            if not kwargs.get('approval_token'):
                return {'result':{'changed':0,'approvalRequired':True,'approvalToken':'c'*32,
                    'warningDetails':[{'key':'p1','shape':'Block','excessStuds':[0,0,.32]}]}}
            self.assertEqual(kwargs['approval_token'],'c'*32)
            return {'operationId':'b'*32,'result':{'changed':1,'undo':True}}
        with TemporaryDirectory() as tmp:
            app=LocationPlaceRegistry(FakeAssets(),PlaceRevisionStore(tmp),studio)
            token=app.operate('scan')['scanToken']
            result=app.operate('sync',scan_token=token,keys=['p1'])
            self.assertTrue(result['approvalRequired'])
            self.assertEqual(app.studio_mutation_counter,0)
            self.assertEqual(app.action_journal(),[])
            app.operate('sync',scan_token=token,keys=['p1'],approval_token=result['approvalToken'])
            self.assertEqual(app.studio_mutation_counter,1)
            self.assertEqual(len(app.action_journal()),1)
            with self.assertRaises(ValueError):
                app.operate('sync',scan_token=token,keys=['p1'],approval_token='c'*32)

    def test_invalid_approval_rejected_before_transport(self):
        for phase,token in [('repair','c'*32),('sync','wrong'),('sync',True)]:
            with self.assertRaisesRegex(ValueError,'approval'):
                run_place_registry_bridge(catalog=build_catalog(FakeAssets()),phase=phase,scan_token='a'*32,keys=['p1'],approval_token=token)

    def test_studio_warning_is_before_recording_and_token_is_single_use(self):
        m=ROOT/'system/studio-plugin/modules'
        sync=(m/'StudioPlaceRegistrySync.luau').read_text('utf8')
        commands=(m/'StudioPlaceRegistryCommands.luau').read_text('utf8')
        self.assertLess(sync.index('approvalRequired=true'),sync.index('TryBeginRecording'))
        self.assertIn('ctx.approvedSignature~=signature',sync)
        self.assertIn('ctx.validate(item.ref)',sync)
        self.assertIn('session.pendingApproval=nil',commands)
        self.assertIn('approval~=pending.token',commands)
        self.assertIn('phase~=pending.phase',commands)
        self.assertIn('table.concat(command.keys,",")~=pending.keys',commands)
