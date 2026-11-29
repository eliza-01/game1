"""Canonical OBB authoring and explicit runtime cutover contracts."""
import copy,json,sys,tempfile,unittest,subprocess,shutil
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from socket_volume_store import SocketVolumeStore,validate,box,TYPES

def read(path):return (ROOT/path).read_text(encoding='utf-8')
class Assets:
    def list(self):return [{'slug':'example'}]
    def get(self,slug):return {'slug':slug} if slug=='example' else None

def volume():return {'frame':[1,2,3,0,0,1,0,1,0,-1,0,0],'size':[4,5,.2]}
def record():return {'groups':{'Plot':{'anchor':'hinge','volume':volume()}},'sockets':{'door_01_handle_inside_socket':{'anchor':'hinge','group':'Plot','use':volume(),'aim':volume()}}}
class SocketVolumesM661(unittest.TestCase):
    def test_roundtrip_and_revision(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp); path=root/'assets/manifests/socket-volumes.json';path.parent.mkdir(parents=True)
            registry=root/'src/shared/world/SocketVolumeRegistry.luau';registry.parent.mkdir(parents=True)
            path.write_text(json.dumps({'schemaVersion':1,'revision':0,'records':{k:{} for k in TYPES}}))
            store=SocketVolumeStore(root,{k:Assets() for k in TYPES})
            self.assertEqual(store.overview()['records']['real_estate'],{})
            payload={'domain':'real_estate','slug':'example','revision':0,'record':{'groups':record()['groups'],'sockets':[]}}
            self.assertEqual(store.save(payload)['revision'],1)
            payload.update(revision=1,record=record());saved=store.save(payload)
            self.assertEqual(saved['records']['real_estate']['example'],record())
            before=path.read_bytes(),registry.read_bytes()
            with self.assertRaises(ValueError):store.save(payload)
            self.assertEqual(before,(path.read_bytes(),registry.read_bytes()))
            registry.write_text('stale')
            self.assertEqual(SocketVolumeStore(root,{k:Assets() for k in TYPES}).overview()['revision'],2)
            self.assertEqual(before[1],registry.read_bytes())
            payload.update(revision=2,record={'groups':[],'sockets':[]});store.save(payload)
            self.assertEqual(store.overview()['records']['real_estate']['example'],{'groups':{},'sockets':{}})
    def test_invalid_geometry(self):
        for mutate in (lambda v:v['size'].__setitem__(0,0),lambda v:v['frame'].__setitem__(0,float('nan')),lambda v:v['frame'].__setitem__(3,3),lambda v:v['frame'].__setitem__(5,-1)):
            v=volume();mutate(v)
            with self.assertRaises(ValueError):box(v)
    def test_no_orphans_or_unregistered_actions(self):
        r=record();r['groups']={}
        with self.assertRaises(ValueError):validate('real_estate',r)
        r=record();r['sockets']['chimney']=r['sockets'].pop('door_01_handle_inside_socket')
        with self.assertRaises(ValueError):validate('real_estate',r)
    def test_actual_geometry(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/socket_volumes_m661.lua'),str(ROOT)],check=True,timeout=15)
    def test_consumers_and_no_old_geometry(self):
        for f in ('src/client/world/DoorInteractionRaycast.luau','src/client/world/HouseSocketAimOcclusion.luau','src/shared/world/HouseSocketAimPolicy.luau'):
            self.assertFalse((ROOT/f).exists())
        for f in ('HouseSocketService','LocationCampfireService','WindmillDoorService'):
            s=read(f'src/server/world/{f}.luau');self.assertIn('Volumes.Allows(',s);self.assertNotIn('.Triggered:Connect',s)
        for f in ('HouseSocketPromptController','HouseFireplaceController'):
            s=read(f'src/client/world/{f}.luau');self.assertIn('Registry.Use(',s);self.assertIn('Registry.Aim(',s)
        s=read('src/client/world/SocketSpatialRegistry.luau');self.assertIn('Geometry.Contains(group.frame,group.size,position)',s);self.assertIn('bucketRevision~=revision',s)
        self.assertNotIn('socketRanges',read('src/shared/GameOptionsRegistry.luau'))
        self.assertIn('SocketVolumeRegistry',read('src/shared/world/SocketVolumeBindings.luau'))
