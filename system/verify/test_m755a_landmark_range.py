"""M755a: actual water/effect logic, authoring validation and Runtime XML preservation."""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree as ET
from test_m740_water_tuner import src, adapt, ROOT
from test_location_runtime_build import fixture, part, sample_cframe
from services.location_runtime_build import RuntimePlaceBuilder
from services.landmark_runtime_validation import inventory


def binary(props, name, data):
    ET.SubElement(props, 'BinaryString', name=name).text = base64.b64encode(data).decode('ascii')


def node(parent, cls, name, ref):
    result=ET.SubElement(parent,'Item',{'class':cls,'referent':ref})
    ET.SubElement(ET.SubElement(result,'Properties'),'string',name='Name').text=name
    return result


def scene(source):
    tree=ET.parse(source)
    ws=tree.getroot().find("Item[@class='Workspace']")
    landmark=node(ws,'Model','VolcanoLandmark','RBX_LANDMARK')
    props=landmark.find('Properties')
    ET.SubElement(props,'token',name='ModelStreamingMode').text='2'
    binary(props,'AttributesSerialize',b'Game1ExtraResidentPrevious\0Default')
    lava=part(landmark,'Lava','Part',sample_cframe(1400),[60,0.2,60],referent='RBX_LAVA')
    props=lava.find('Properties')
    ET.SubElement(props,'bool',name='Anchored').text='true'
    binary(props,'Tags',b'Game1WaterSurface\0Game1ExtraRangeVisual')
    binary(props,'AttributesSerialize',b'Game1WaterGroup\0Game1WaterProfile\0Game1ExtraRangeFull\0Game1ExtraRangeHide\0')
    light=node(lava,'PointLight','Glow','RBX_LIGHT')
    binary(light.find('Properties'),'AttributesSerialize',b'Game1ExtraRangeHide\0')
    anchor=node(lava,'Attachment','Game1FireDirectionBlock','RBX_FIRE_ANCHOR')
    fire=node(anchor,'ParticleEmitter','Game1BlockFire','RBX_FIRE')
    binary(fire.find('Properties'),'AttributesSerialize',b'Game1ExtraRangeHide\0Game1BlockFire\0')
    ET.SubElement(ET.SubElement(fire.find('Properties'),'Content',name='Texture'),'uri').text='rbxassetid://12345'
    tree.write(source,encoding='utf-8',xml_declaration=True)
    return tree,landmark,lava


class LandmarkRangeM755a(unittest.TestCase):
    def test_build_preserves_exact_range_and_resident_landmark(self):
        with tempfile.TemporaryDirectory() as td:
            root=Path(td);source,rows=fixture(root)
            tree,landmark,lava=scene(source)
            builder=RuntimePlaceBuilder(root); meta=builder.inspect(rows)
            self.assertEqual((meta['landmarkRangeCount'],meta['landmarkResidentCount']),(3,1))
            result=builder.prepare(rows,expected_sha=meta['sourceSha256'],snapshot_id=1,catalog_digest='test')
            self.assertEqual(inventory(tree),inventory(ET.parse(result['runtimePath'])))
            report=json.loads(Path(result['reportPath']).read_text(encoding='utf-8'))
            self.assertEqual((report['landmarkRangeCount'],report['landmarkResidentCount']),(3,1))
            self.assertEqual(result['landmarkRangeCount'],3)

    def test_invalid_residency_and_managed_ranges_fail_preflight(self):
        with tempfile.TemporaryDirectory() as td:
            root=Path(td);source,rows=fixture(root)
            tree,landmark,lava=scene(source)
            builder=RuntimePlaceBuilder(root)
            anchored=lava.find('./Properties/bool[@name="Anchored"]');anchored.text='false'
            tree.write(source,encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'anchored Parts'): builder.inspect(rows)
            anchored.text='true'
            mode=landmark.find('./Properties/token[@name="ModelStreamingMode"]');mode.text='0'
            tree.write(source,encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'streaming mode'): builder.inspect(rows)
            mode.text='2'
            mesh=next(x for x in tree.iter('Item') if x.get('referent')=='RBX_MESH_0')
            binary(mesh.find('Properties'),'Tags',b'Game1ExtraRangeVisual')
            binary(mesh.find('Properties'),'AttributesSerialize',b'Game1ExtraRangeHide')
            tree.write(source,encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'managed placement LOD'): builder.inspect(rows)

    def test_actual_water_renderer_and_range_authoring_validation(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        code=src('system/verify/water_tuner_m740.lua').split('local function close',1)[0]
        for marker,module in (('-- PROFILE','WaterProfile'),('-- TEXTURES','WaterTextures'),('-- RENDERER','WaterSurfaceRenderer')):
            body=src('src/shared/world/'+module+'.luau').replace('local Profile = require(script.Parent.WaterProfile)','').replace('local Textures = require(script.Parent.WaterTextures)','')
            code=code.replace(marker,adapt(body))
        # A non-Roblox Lua compatibility check; actual plugin UI still needs Studio.
        code+='\nlocal Range=(function()\n'+adapt(src('system/studio-plugin/modules/StudioExtraRange.luau'))+'\nend)()\n'
        code+='''
assert(Range.Validate('water','200','1000').full==200)
assert(not Range.Validate('water','200','220'))
assert(not Range.Validate('light','0','10000.5'))
assert(Range.Validate('fire','bad','1500').full==nil)
local p=Profile.Normalize({distance=180,maxRipples=0})
local a,b=part(0,0,10,10),part(20,0,10,10)
a:SetAttribute('Game1ExtraRangeFull',300);a:SetAttribute('Game1ExtraRangeHide',1500)
b:SetAttribute('Game1ExtraRangeFull',100);b:SetAttribute('Game1ExtraRangeHide',800)
assert(Profile.AnimationDistance(a,p)==300 and Profile.AnimationDistance(b,p)==100)
local r=Renderer.new(p);r:Add(a,0);r:Add(b,0)
assert(r.views[a].texture.LocalTransparencyModifier==1)
r:Step(1,v3(200,0,0));assert(r.views[a].near and not r.views[b].near)
assert(r.views[a].texture.LocalTransparencyModifier==0 and r.views[b].texture.LocalTransparencyModifier==1)
local phase=r.views[b].texture.OffsetStudsU
r:Step(2,v3(200,0,0));assert(r.views[b].texture.OffsetStudsU==phase)
r:Step(3,v3(600,0,0));assert(r.sleeping and r.views[a].texture.LocalTransparencyModifier==1)
r:Step(4,v3(0,0,0));assert(not r.sleeping and r.views[b].near and r.views[b].texture.LocalTransparencyModifier==0)
a.LocalTransparencyModifier=1;r:Step(5,v3(0,0,0));assert(not r.views[a].near and r.views[a].texture.LocalTransparencyModifier==1)
a.LocalTransparencyModifier=0;a:SetAttribute('Game1ExtraRangeFull',nil);a:SetAttribute('Game1ExtraRangeHide',nil)
r:Step(6,v3(0,0,0));assert(r.views[a].extraFull==nil and r.views[a].texture.LocalTransparencyModifier==0)
r:Destroy()
print('M755a water per-object FULL / static / parent-hide / restore: OK')
'''
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'m755a.lua';file.write_text(code,encoding='utf-8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_actual_static_part_distance_mask(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        stream=src('src/client/world/LocationWorldStreamer.luau')
        function=stream.split('local function sampleVisuals(',1)[1].split('\nlocal function transform',1)[0]
        code='local function sampleVisuals('+function
        # Convert the exact function's Luau expression/continue syntax for the engine-double test.
        code=code.replace('if full then visuals else visualDirty','full and visuals or visualDirty')
        code=code.replace('for part, record in batch do','for part, record in pairs(batch) do\n        repeat')
        code=code.replace('continue','break')
        code=code.replace('local visible = if extraValid then Policy.WithinRange(delta.Magnitude, record.visible, distanceLimit, 10)\n            else Policy.VisualWithin(delta.Magnitude, record.visible, distanceLimit)',
                          'local visible; if extraValid then visible=Policy.WithinRange(delta.Magnitude, record.visible, distanceLimit, 10) else visible=Policy.VisualWithin(delta.Magnitude, record.visible, distanceLimit) end')
        code=code.replace('if visible then record.original else 1','visible and record.original or 1')
        code=code.replace('            record.visible = visible\n        end\n    end\nend','            record.visible = visible\n        end\n        until true\n    end\nend')
        policy=src('src/shared/world/LocationLodDistancePolicy.luau')
        policy=policy.replace('return table.freeze(Policy)','return Policy').replace('index += 1','index = index + 1').replace('index -= 1','index = index - 1')
        policy=policy.replace('local states = if config.mode == "lod1"\n        then {"FULL", "LOD1", "UNLOADED"} else {"FULL", "UNLOADED"}', 'local states = config.mode == "lod1" and {"FULL", "LOD1", "UNLOADED"} or {"FULL", "UNLOADED"}')
        policy=policy.replace('local thresholds = if config.mode == "lod1" then {a,b} else {b}', 'local thresholds = config.mode == "lod1" and {a,b} or {b}')
        prefix="""
table.freeze=function(t) return t end
local Policy=(function()\n"""+policy+"""\nend)()
local Workspace={}
local VISUAL_TAG, EXTRA_VISUAL_TAG, EXTRA_HIDE='Game1DistanceVisual','Game1ExtraRangeVisual','Game1ExtraRangeHide'
local visuals,visualDirty={},{}
local CollectionService={HasTag=function(_,part,tag) return part.tags[tag] end}
local typeof=type
local V={};V.__index=V
V.__mul=function(a,b) return setmetatable({X=a.X*b,Y=a.Y*b,Z=a.Z*b},V) end
local function vec(x,y,z) return setmetatable({X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)},V) end
Vector3={new=vec}
local function removeVisual(part) visuals[part]=nil end
local function part(extra,distance)
    local p={tags={[EXTRA_VISUAL_TAG]=extra},attrs={[EXTRA_HIDE]=extra and distance or nil,Game1VisualDistanceStuds=not extra and distance or nil},Size=vec(20,20,20),CFrame={PointToObjectSpace=function(_,point) return point end},LocalTransparencyModifier=.2}
    function p:GetAttribute(k) return self.attrs[k] end
    function p:IsDescendantOf(_) return true end
    visuals[p]={original=.2,visible=nil}
    return p
end
"""
        suffix="""
local a,b=part(true,1500),part(false,100)
local d={enabled=false}
sampleVisuals(vec(1000,0,0),nil,d,true);assert(a.LocalTransparencyModifier==.2 and b.LocalTransparencyModifier==1)
sampleVisuals(vec(1525,0,0),nil,d,true);assert(a.LocalTransparencyModifier==1)
sampleVisuals(vec(1505,0,0),nil,d,true);assert(a.LocalTransparencyModifier==.2)
a.attrs[EXTRA_HIDE]=nil;sampleVisuals(vec(4000,0,0),nil,d,true);assert(a.LocalTransparencyModifier==.2)
sampleVisuals(vec(0,0,0),nil,d,true);assert(b.LocalTransparencyModifier==.2)
print('M755a static Part / standard mesh distance / hysteresis: OK')
"""
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'m755a_mask.lua';file.write_text(prefix+code+suffix,encoding='utf-8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_existing_schedulers_and_one_visual_owner(self):
        stream=src('src/client/world/LocationWorldStreamer.luau')
        self.assertEqual(stream.count('RunService.Heartbeat:Connect'),1)
        self.assertIn('EXTRA_VISUAL_TAG',stream)
        self.assertIn('state.extraAddedConnection, state.extraRemovedConnection',stream)
        self.assertIn('if observe or readinessDue then observeEffects(position) end',stream)
        self.assertIn('Profile.AnimationDistance(part,group.profile)',src('src/client/world/WaterSurfaceController.luau'))
        plugin=src('system/studio-plugin/modules/StudioExtraRange.luau')
        self.assertIn('TryBeginRecording',plugin)
        self.assertIn('Enum.ModelStreamingMode.Persistent',plugin)
        self.assertNotIn('obj.Parent =',plugin)
        self.assertIn('StudioExtraRange).Install',src('system/studio-plugin/Game1Bridge.server.luau'))
        self.assertIn('StudioExtraRange',json.loads(src('system/studio-plugin/plugin.project.json'))['tree']['modules'])

if __name__=='__main__': unittest.main()
