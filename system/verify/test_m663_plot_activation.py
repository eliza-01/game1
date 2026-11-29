"""M663: plot-owned activation, no per-asset plot geometry or nearest fallback."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from socket_volume_store import SocketVolumeStore, PLOT_GROUP, TYPES, validate


def read(path): return (ROOT/path).read_text(encoding='utf-8')
def volume(): return {'frame':[0,0,0,1,0,0,0,1,0,0,0,1],'size':[5,6,.3]}
def record():
    return {'groups':{'House':{'anchor':'$root','volume':volume()}},'sockets':{
        'door_01_handle_inside_socket':{'anchor':'door_01_hinge_socket','group':PLOT_GROUP,'use':volume(),'aim':volume()},
        'fireplace_01_socket':{'anchor':'fireplace_01_socket','group':'House','use':volume(),'aim':volume()}}}

class Assets:
    def list(self):return [{'slug':'house_level5_01'}]
    def get(self,slug):return next((a for a in self.list() if a['slug']==slug),None)

class PlotActivationM663(unittest.TestCase):
    def test_plot_is_reference_not_geometry(self):
        r=record();self.assertEqual(validate('real_estate',r),r)
        r['groups'][PLOT_GROUP]={'anchor':'$root','volume':volume()}
        with self.assertRaises(ValueError):validate('real_estate',r)
        r=record();r['sockets']['door_01_handle_inside_socket']['group']='missing'
        with self.assertRaises(ValueError):validate('real_estate',r)
        r=record();del r['sockets']['fireplace_01_socket'];r['groups']={}
        self.assertEqual(validate('real_estate',r),r)

    def test_store_roundtrip_does_not_touch_placement_or_use_aim(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);p=root/'assets/manifests/socket-volumes.json';p.parent.mkdir(parents=True)
            registry=root/'src/shared/world/SocketVolumeRegistry.luau';registry.parent.mkdir(parents=True)
            placement=p.with_name('real-estate-placements.json');placement.write_text('existing plot placement data')
            p.write_text(json.dumps({'schemaVersion':1,'revision':0,'records':{k:{} for k in TYPES}}))
            store=SocketVolumeStore(root,{k:Assets() for k in TYPES})
            self.assertEqual(store.overview()['plotGroup'],PLOT_GROUP)
            r=record();old=r['sockets']['door_01_handle_inside_socket'];old['group']='House'
            saved=store.save({'domain':'real_estate','slug':'house_level5_01','revision':0,'record':r})
            self.assertEqual(saved['records']['real_estate']['house_level5_01']['sockets']['door_01_handle_inside_socket']['group'],'House')
            old['group']=PLOT_GROUP
            saved=store.save({'domain':'real_estate','slug':'house_level5_01','revision':1,'record':r})
            self.assertEqual(saved['records']['real_estate']['house_level5_01'],record())
            self.assertEqual(placement.read_text(),'existing plot placement data')
            self.assertEqual(SocketVolumeStore._compiled(saved),registry.read_text())
            self.assertIn('"$plot"',registry.read_text())
            self.assertNotIn('["$plot"]=',registry.read_text())
            self.assertEqual(SocketVolumeStore(root,{k:Assets() for k in TYPES}).overview()['revision'],2)

    def test_actual_plot_contract_group_lifecycle_and_server_validation(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/plot_activation_m663.lua'),str(ROOT)],check=True,timeout=15)

    def test_shared_producer_consumer_wiring(self):
        s=read('src/shared/world/PlotVolumeContract.luau')
        self.assertIn(f'Plot.Group = "{PLOT_GROUP}"',s)
        bindings=read('src/shared/world/SocketVolumeBindings.luau')
        self.assertIn('Plot.Volume(Bindings.PlotFolder(record.owner),Workspace)',bindings)
        self.assertIn('return volume.CFrame,volume.Size',bindings)
        self.assertIn('local frame,size = Bindings.Activation(record)',bindings)
        registry=read('src/client/world/SocketSpatialRegistry.luau')
        self.assertIn('plotGroups:Acquire(folder,owner)',registry)
        self.assertIn('plotGroups:Release(state.plotGroup,state.owner)',registry)
        self.assertIn('entry.group.entries[entry]=nil',registry)
        self.assertIn('for _,group in pairs(plotGroups.byFolder)',registry)
        self.assertIn('if group.isPlot then frame,size=plotGroups:Frame(group)',registry)
        self.assertIn('else mark(owner) end',registry)
        for f in ('HouseSocketService','LocationCampfireService','WindmillDoorService'):
            self.assertIn('Volumes.Allows(',read(f'src/server/world/{f}.luau'))
        plugin=read('system/studio-plugin/modules/StudioSocketVolumeAuthoring.luau')
        for marker in ('loaded.plotGroup==Plot.Group','Plot.Volume(plotFolder,Workspace)','Existing · read-only','Add Local Activation Volume','draft.group==Plot.Group'):
            self.assertIn(marker,plugin)
        self.assertIn('data.plotGroup',read('system/control-center/static/socket-volumes.js'))
        manifest=json.loads(read('system/studio-plugin/plugin.project.json'))
        self.assertEqual(manifest['tree']['modules']['PlotVolumeContract']['$path'],'../../src/shared/world/PlotVolumeContract.luau')
        self.assertIn('Plot.Volume(folder,workspace)',read('system/studio-plugin/modules/StudioPlotsCatalog.luau'))
        self.assertIn('Plot.IsVolume(instance,Workspace)',read('src/server/world/PlotMarkerVisibilityService.luau'))
        self.assertIn('row.anchor:IsA("BasePart") then row.anchor',read('src/client/dev/HouseSocketDebugController.luau'))
        self.assertIn('missingPlotVolumes',read('src/client/dev/LodDebugController.luau'))

if __name__=='__main__':unittest.main()
