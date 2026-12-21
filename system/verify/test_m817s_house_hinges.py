"""M817s: shared rigid pose, independent authored shutters and native LOD retention."""
from copy import deepcopy
from pathlib import Path
import shutil, subprocess, sys, tempfile, unittest
from xml.etree import ElementTree as ET
ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'system/control-center'),str(ROOT/'system/asset-manager')]
from socket_volume_store import validate, coverage, SocketVolumeStore
from real_estate.rig_features import moving_hinges, staged_skin_error
from real_estate.rig_publication_policy import publication_analysis
from services.house_runtime_compilation import inspect,transform,payload
from test_m388_house_runtime_integration import build_source,selected,item
from test_m817l_house_shutter_publication import report,SHUTTERS

class HouseHinges(unittest.TestCase):
    def test_motion_validation_and_registry(self):
        name=SHUTTERS[0]; box={'frame':[0,0,0,1,0,0,0,1,0,0,0,1],'size':[1,2,3]}
        record={'groups':{'house':{'anchor':'$root','volume':box}},'sockets':{name:{'anchor':name,'group':'$plot','use':box,'aim':box,'motion':{'openDegrees':-95,'seconds':.6}}}}
        # Use the existing Plot reference; no additional group required.
        record['groups']={}
        result=validate('real_estate',record)
        self.assertEqual(result['sockets'][name]['motion'],{'openDegrees':-95.,'seconds':.6})
        for k,v in [('openDegrees',0),('openDegrees',181),('seconds',0),('seconds',6)]:
            bad=deepcopy(record);bad['sockets'][name]['motion'][k]=v
            with self.assertRaises(ValueError):validate('real_estate',bad)
        bad=deepcopy(record);bad['sockets'][name]['anchor']='chest_01_socket'
        with self.assertRaises(ValueError):validate('real_estate',bad)
        compiled=SocketVolumeStore._compiled({'revision':1,'records':{'real_estate':{'house_level2_01':result},'location_assets':{}}})
        self.assertIn('["openDegrees"]=-95.0',compiled)
        row=coverage('real_estate',{'slug':'house_level2_01','skeleton':report()},{})
        self.assertTrue(set(SHUTTERS)<=set(row['allowed']))
        self.assertNotIn('window_99_shutter_01_socket',row['allowed'])
    def test_mixed_window_manifest_and_roundtrip_guard(self):
        source=report(); window=source['meshes'][-1];window['hingeSkinVersion']=2;window['shutterSkin']['unweightedVertices']=5
        result=publication_analysis(source)
        actual=result['meshes'][-1]
        self.assertEqual(moving_hinges(actual),set(SHUTTERS))
        self.assertEqual({b['name'] for b in actual['publicationBones']},set(SHUTTERS)|{'rig_static'})
        self.assertNotIn('rig_static',{b['name'] for b in result['carrierBones']})
        valid={'rigidPublicationSkin':{'stationaryVertices':5,'unweightedVertices':0,'blendedVertices':0}}
        self.assertIsNone(staged_skin_error(valid,actual))
        valid['rigidPublicationSkin']['blendedVertices']=1
        self.assertIsNotNone(staged_skin_error(valid,actual))
    def test_actual_runtime_xml_keeps_weighted_door_and_window(self):
        with tempfile.TemporaryDirectory() as d:
            path=build_source(Path(d)/'source.rbxlx');tree=ET.parse(path);inputs=selected();house=inputs['house_level5_01']['house']
            house['skeleton']={'meshes':[{'name':'door','influencedBones':['door_01_hinge_socket']}]}
            rows=inspect(tree,inputs)
            self.assertEqual([x['name'] for x in rows[0]['parts']],['window_frames_glass'])
            self.assertEqual(transform(rows,inputs),1)
            self.assertEqual(tree.find('.//Item[@referent="RBX_DOOR_PART"]').get('class'),'MeshPart')
            self.assertEqual(tree.find('.//Item[@referent="RBX_HINGE"]').get('class'),'Bone')
            self.assertEqual(tree.find('.//Item[@referent="RBX_GLASS"]').get('class'),'Part')
            self.assertEqual(len(payload(rows,inputs)['types']['house_level5_01']['parts']),1)
            tree=ET.parse(path);window=tree.find('.//Item[@referent="RBX_GLASS"]')
            item(window,SHUTTERS[0],'Bone','RBX_SHUTTER')
            house['skeleton']['meshes'].append({'name':'window_frames_glass','influencedBones':[SHUTTERS[0]]})
            inputs['house_level5_01']['profile']['mode']='full'
            rows=inspect(tree,inputs);self.assertEqual(transform(rows,inputs),0)
            self.assertEqual(window.get('class'),'MeshPart')
            self.assertIsNone(payload(rows,inputs))
    def test_shared_actual_pose_and_server_state(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua engine doubles unavailable')
        rig=(ROOT/'src/shared/world/HouseHingeRig.luau').read_text('utf-8').split('function Rig.Apply',1)[1]
        rig='local Rig={}\nfunction Rig.Apply'+rig
        rig=rig.replace('in binding.joints do','in ipairs(binding.joints) do').replace('if opening then openSeconds else closeSeconds','opening and openSeconds or closeSeconds').replace('(if opening then smooth else 1 - smooth)','(opening and smooth or 1 - smooth)')
        srv=(ROOT/'src/server/world/HouseHingeService.luau').read_text('utf-8').split('local Service={}',1)[1]
        srv='local Service={}'+srv
        for x in ['active','bindings','entry']:srv=srv.replace('in '+x+' do','in pairs('+x+') do')
        srv=srv.replace('if invalid[name] then continue end','assert(not invalid[name])').replace('if open then 1 else 0','open and 1 or 0').replace('if item.open then 1 else 0','item.open and 1 or 0').replace('if open then Workspace:GetServerTimeNow()-seconds-1 else 0','open and (Workspace:GetServerTimeNow()-seconds-1) or 0').replace('if item.open then now else -now','item.open and now or -now').replace('accumulated+=dt','accumulated=accumulated+dt').replace('accumulated%=1/30','accumulated=accumulated%(1/30)')
        code='''table.freeze=function(t)return t end;math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end;typeof=type
CFrame={fromAxisAngle=function(axis,angle)return angle end}
local Rig=(function()\n'''+rig+'''\nend)()
local now=100;local queue={};local clock
local Workspace={GetServerTimeNow=function()return now end}
local CollectionService={AddTag=function()end,RemoveTag=function()end}
local RunService={Heartbeat={Connect=function(_,fn)clock=fn;return {Disconnect=function()clock=nil end}end}}
task={delay=function(_,fn)table.insert(queue,fn)end}
local door={attrs={}};local house={attrs={}}
for _,o in ipairs({door,house})do function o:SetAttribute(k,v)self.attrs[k]=v end;function o:GetAttribute(k)return self.attrs[k]end end
function house:FindFirstChild()return door end
Rig.Door='door';Rig.Tag='tag';Rig.Attribute=function(n)return n end;Rig.Settings=function()return math.pi/2,.42 end
local bone={Parent=true,WorldCFrame={}};local joint={bone=bone,axis='Y'}
Rig.BindHouse=function()return {door={joints={joint}},shutter={joints={joint}}}end
local suspended,restored=0,0
local passable=false
local Collision={Bind=function()return {door={{}},shutter={}},{} end,Pose=function()end,
 SetDoorPassable=function(_,value)
  if passable~=value then
   if value then suspended=suspended+1 else restored=restored+1 end
  end
  passable=value
 end,
 Suspend=function()return{}end,Restore=function()end}
local service=(function()\n'''+srv+'''\nend)()
local b={joints={joint}};Rig.Apply(b,math.pi/2);assert(bone.Transform==math.pi/2)
local f,m=Rig.Fraction(100,100.21,.42,.42);assert(math.abs(f-.5)<1e-8 and m)
service.Register(house,{door=true,shutter=true});assert(service.Ready(house,'door'))
assert(service.Toggle(house,'shutter'));assert(service.IsOpen(house,'shutter') and not service.IsOpen(house,'door'));assert(clock==nil)
assert(not service.Toggle(house,'shutter'));table.remove(queue,1)();assert(not service.IsMoving(house,'shutter'))
assert(service.Toggle(house,'door'));assert(clock and suspended==1 and door.attrs.Game1DoorMoving)
now=101;clock(.05);assert(clock==nil and restored==0 and passable and door.attrs.Game1DoorOpen and not door.attrs.Game1DoorMoving)
assert(service.Toggle(house,'door'));assert(suspended==1);service.Cleanup(house);assert(clock==nil)
for _,fn in ipairs(queue)do fn()end;assert(restored==1)
print('M817s common pose and independent server hinge lifecycle PASS')
'''
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'test.lua';p.write_text(code,encoding='utf-8');subprocess.run([lua,str(p)],check=True,timeout=10)
