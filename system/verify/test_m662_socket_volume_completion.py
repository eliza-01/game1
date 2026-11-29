"""M662 offline contract tests; Studio Edit/Play and published DEV separate."""
import json, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from socket_volume_store import SocketVolumeStore, TYPES, coverage, validate

def text(path): return (ROOT/path).read_text(encoding='utf-8')
def vol(): return {'frame':[0,0,0,1,0,0,0,1,0,0,0,1], 'size':[8,4,.2]}
class Assets:
    def __init__(self, rows): self.rows=rows
    def list(self): return self.rows
    def get(self,slug): return next((a for a in self.rows if a['slug']==slug),None)
class M662(unittest.TestCase):
    def test_real_source_inventory_no_guessed_geometry(self):
        houses=json.loads(text('assets/manifests/real-estate.json'))['items']
        locations=json.loads(text('assets/manifests/location-assets.json'))['items']
        rows={a['slug']:coverage('real_estate',a,{}) for a in houses}
        self.assertIn('chest_01_socket',rows['house_level1_01']['expected'])
        self.assertIn('fireplace_01_socket',rows['house_level5_01']['expected'])
        self.assertIn('Door lock visual: canonical inside mount missing in source',rows['house_level2_01']['issues'])
        for slug,key in [('campfire_01','fire_socket'),('windmill_02','windmill_door_handle_socket')]:
            a=next(a for a in locations if a['slug']==slug)
            r=coverage('location_assets',a,{})
            self.assertEqual(r['allowed'],[key]);self.assertIn(key,r['expected'])
        self.assertEqual(coverage('location_assets',{'slug':'tree'}, {})['allowed'],[])
    def test_root_only_for_activation_and_asset_bound_actions(self):
        r={'groups':{'Plot':{'anchor':'$root','volume':vol()}},'sockets':{'fire_socket':{'anchor':'fire_socket','group':'Plot','use':vol(),'aim':vol()}}}
        self.assertEqual(validate('location_assets',r)['groups']['Plot']['anchor'],'$root')
        r['sockets']['fire_socket']['anchor']='$root'
        with self.assertRaises(ValueError):validate('location_assets',r)
        r['sockets']['fire_socket']['anchor']='fire_socket'
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);path=root/'assets/manifests/socket-volumes.json';path.parent.mkdir(parents=True)
            registry=root/'src/shared/world/SocketVolumeRegistry.luau';registry.parent.mkdir(parents=True)
            path.write_text(json.dumps({'schemaVersion':1,'revision':0,'records':{k:{} for k in TYPES}}))
            store=SocketVolumeStore(root,{'real_estate':Assets([]),'location_assets':Assets([{'slug':'windmill_02'},{'slug':'campfire_01'}])})
            before=path.read_bytes(),registry.read_bytes()
            with self.assertRaisesRegex(ValueError,'no mechanic'):
                store.save({'domain':'location_assets','slug':'windmill_02','revision':0,'record':r})
            self.assertEqual(before,(path.read_bytes(),registry.read_bytes()))
            saved=store.save({'domain':'location_assets','slug':'campfire_01','revision':0,'record':r})
            self.assertEqual(saved['revision'],1);self.assertIn('"$root"',registry.read_text())
    def test_geometry_and_spatial_grid(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/socket_volumes_m662.lua'),str(ROOT)],check=True,timeout=15)
    def test_root_and_stable_door_contract(self):
        frames=text('src/shared/world/SocketVolumeFrames.luau');door=text('src/server/world/HouseDoorService.luau')
        for s in (frames,door):
            self.assertIn('Game1DoorClosedLocalPivot',s);self.assertNotIn('Game1DoorClosedWorldPivot',s)
        self.assertIn('owner:GetPivot()*reference*current:ToObjectSpace(actual)',frames)
        self.assertIn('house:GetPivot():ToObjectSpace(door:GetPivot())',door)
        self.assertIn('if anchor:IsA("Model") then return anchor:GetPivot() end',frames)
        registry=text('src/client/world/SocketSpatialRegistry.luau')
        self.assertIn('grid:SetBounds(group,Geometry.BoundsXZ(frame,size))',registry)
        self.assertIn('node:GetPropertyChangedSignal("PrimaryPart")',registry)
        self.assertIn('for group in pairs(membership(position))',registry)
    def test_authoring_workflow_and_install(self):
        s=text('system/studio-plugin/modules/StudioSocketVolumeAuthoring.luau')
        for part in ('folder.Archivable=false','part.Archivable=false','draft.anchor=name','groupChoices(panel,draft.group,function(id) draft.group=id end)', 'Frames.RootAnchor','table.find(assetInfo.allowed,key)','Confirm removal of','Mechanics attachment missing or ambiguous'):
            self.assertIn(part,s)
        installer=text('system/studio-plugin/install.ps1')
        self.assertIn("'StudioSocketVolumeAuthoring'",installer)
        self.assertIn('Game1Authoring',text('system/control-center/services/location_runtime_build.py'))
        self.assertIn('Authoring coverage',text('system/control-center/static/socket-volumes.js'))
    def test_manifest_and_mechanics_references(self):
        data=json.loads(text('assets/manifests/socket-volumes.json'))
        self.assertEqual(SocketVolumeStore._compiled(data),text('src/shared/world/SocketVolumeRegistry.luau'))
        from mechanics.catalog import DOMAINS,SOURCES
        for domain in DOMAINS:
            for item in domain['items']:
                for ref in item['sources']:
                    self.assertIn(ref,SOURCES)
                    # Scope this assertion to socket system; some unrelated payloads are omitted in dumps.
                    if ref.startswith('socket-volume'): self.assertTrue((ROOT/SOURCES[ref][0]).is_file())
