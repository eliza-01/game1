"""M796b: geometry and migration through actual LocationStore and Bridge contract."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from location_store import LocationStore

ID = 'location-123456789abc'
ROTATED = [10.5, 37, -2.25, 0, -1, 0, 1, 0, 0, 0, 0, 1]

def part(shape='Block'):
    return {'shape':shape, 'size':[8,4,12], 'worldCFrame':ROTATED[:]}

class VolumeContract(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name); self.calls = []
        self.parts = [part(s) for s in ('Block','Ball','Cylinder','Wedge','CornerWedge')]
        self.store = LocationStore(self.root, self.bridge)

    def bridge(self, action, **kw):
        self.calls.append((action, kw))
        return {'placeId':42,'captured':True,'parts':copy.deepcopy(self.parts),
                'synchronized':True,'markerPath':'Workspace.system.Game1Authoring.Locations.zone',
                'syncedLocationIds':[r['locationId'] for r in kw.get('records',[])]}

    def test_exact_world_frames_all_shapes_roundtrip_and_restore(self):
        draft = self.store.capture({'locationId':ID,'name':'Upper floor'})['draft']
        self.assertEqual(self.store.snapshot()['recordCount'],0)
        self.assertEqual(draft['parts'],self.parts)
        row = self.store.register(draft)['record']
        self.assertEqual(row['partCount'],5)
        self.assertEqual(self.calls[-1][1]['parts'], self.parts)
        payload = self.store._runtime_payload(self.store._load())
        self.assertEqual(payload['schemaVersion'],2)
        self.assertEqual(payload['records'][0]['parts'],self.parts)
        self.assertNotIn('points',payload['records'][0])
        self.assertEqual(self.store.restore()['recordCount'],1)
        self.assertEqual(self.calls[-1][1]['records'][0]['parts'],self.parts)
        self.assertTrue(self.store.validate()['registryCurrent'])
        self.parts = [part('Cylinder')]
        updated = self.store.register(self.store.capture(row)['draft'])['record']
        self.assertEqual(updated['locationId'],ID)
        self.assertEqual(updated['partCount'],1)
        self.assertEqual(self.store.snapshot()['recordCount'],1)

    def test_bad_geometry_never_commits_or_calls_bridge(self):
        draft = self.store.capture({'locationId':ID,'name':'Bad'})['draft']
        before = self.store.manifest_path.read_bytes(); count = len(self.calls)
        bads = [[], [part()]*257, [part('MeshPart')], [{**part(),'size':[0,2,3]}],
                [{**part(),'size':[1,2,float('inf')]}], [{**part(),'worldCFrame':[0]*12}],
                [{**part(),'worldCFrame':[0,0,0,-1,0,0,0,1,0,0,0,1]}],
                [{**part(),'worldCFrame':[0,0,0,1,0,0,1,1,0,0,0,1]}]]
        for parts in bads:
            with self.subTest(parts=str(parts)[:60]), self.assertRaises(ValueError):
                self.store.register({**draft,'parts':parts})
        self.assertEqual(self.store.manifest_path.read_bytes(),before)
        self.assertEqual(len(self.calls),count)

    def test_polygon_migration_preserves_backup_id_and_no_fake_height(self):
        polygon = {'schemaVersion':1,'project':'game1','records':{ID:{'locationId':ID,'name':'Old Village','placeId':42,'points':[{'x':0,'y':0,'z':0},{'x':10,'y':0,'z':0},{'x':0,'y':0,'z':10}]}}}
        self.store.manifest_path.write_text(json.dumps(polygon),encoding='utf8')
        store = LocationStore(self.root,self.bridge)
        backup = store.manifest_path.with_name('locations.polygon-v1.backup.json')
        self.assertEqual(json.loads(backup.read_text()),polygon)
        row = store.snapshot()['records'][0]
        self.assertTrue(row['needsCapture']);self.assertEqual(row['locationId'],ID)
        self.assertEqual(store._runtime_payload(store._load())['records'],[])
        with self.assertRaisesRegex(ValueError,'Recapture'): store.restore()
        with self.assertRaisesRegex(ValueError,'recapture'): store.validate()
        row = store.register(store.capture(row)['draft'])['record']
        self.assertEqual(row['locationId'],ID);self.assertFalse(row.get('needsCapture',False))
        self.assertTrue(store.validate()['registryCurrent'])
        self.assertEqual(json.loads(backup.read_text()),polygon)

    def test_packaged_shared_geometry_and_runtime_cleanup(self):
        plugin = ROOT/'system/studio-plugin'; modules = plugin/'modules'
        manifest = json.loads((plugin/'plugin.project.json').read_text())
        self.assertEqual(manifest['tree']['modules']['StudioPrimitiveGeometry']['$path'],'modules/StudioPrimitiveGeometry.luau')
        zone = (modules/'LocationCommands.luau').read_text()
        for name in ('LocationCommands','StudioLocationCollisionAuthoring','StudioLocationCollisionParts'):
            self.assertIn('require(script.Parent.StudioPrimitiveGeometry)',(modules/(name+'.luau')).read_text())
        for code in ('item.CanCollide = false','item.CanTouch = false','item.CanQuery = false','item.CastShadow = false','item.CFrame:GetComponents()','Selection:Get()'):
            self.assertIn(code,zone)
        capture=zone.split('local function captureResult',1)[1].split('local function validatePlace',1)[0]
        for code in ('item.Parent =','item:Destroy()','item.CFrame =','item.Size ='):
            self.assertNotIn(code,capture)
        self.assertNotIn('plugin:Activate',zone)
        self.assertIn('instance:Destroy()', (ROOT/'src/server/world/Game1AuthoringCleanupService.luau').read_text())

if __name__ == '__main__': unittest.main()
