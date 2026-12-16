"""M817u: collision proxy framing from published hinge rest anchors, not MeshPart.Size."""
from pathlib import Path
import json
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from real_estate.studio_sync import _hinge_rest_anchors


class HingeImportedBounds(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        data = json.loads((ROOT / 'assets/manifests/real-estate.json').read_text('utf-8'))
        cls.house = next(row for row in data['items'] if row['slug'] == 'house_level2_01')
        cls.windows = next(m for m in cls.house['skeleton']['meshes'] if m['name'] == 'windows')

    def test_real_house_four_anchor_coordinates_and_bounds(self):
        anchors = _hinge_rest_anchors(self.windows)
        self.assertEqual(len(anchors), 4)
        self.assertAlmostEqual(anchors['window_01_shutter_01_socket'][0], 9.6409054)
        self.assertAlmostEqual(anchors['window_01_shutter_01_socket'][1], 7.8936243)
        self.assertAlmostEqual(anchors['window_01_shutter_01_socket'][2], 2.4292748)
        self.assertEqual(set(anchors), set(self.windows['hingeBounds']))
        for name, pos in anchors.items():
            bound = self.windows['hingeBounds'][name]
            self.assertEqual(len(pos), 3)
            self.assertGreater(sum(dim > 1e-5 for dim in bound['size']), 1)

    def test_missing_frame_does_not_generate_fictional_pivot(self):
        copy = dict(self.windows)
        copy['bones'] = [{'name': 'window_01_shutter_01_socket', 'parent': '', 'matrixLocal': [0]*12}]
        copy['influencedBones'] = ['window_01_shutter_01_socket']
        with self.assertRaisesRegex(ValueError, 'reinspect original FBX'):
            _hinge_rest_anchors(copy)

    def test_actual_luau_logic_accepts_valid_skinned_bounds_and_rejects_bad_bones(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua engine unavailable')
        path = ROOT / 'system/studio-plugin/modules/StudioRealEstateHingeCollision.luau'
        source = path.read_text('utf-8')
        self.assertNotIn('localBounds(mesh,pivot)', source)
        self.assertIn('bone.WorldCFrame.Position', source)
        self.assertIn('published hinge spacing disagrees', source)
        self.assertIn('validEnvelope(mesh, placement)', source)
        source = source.replace('local Collision = require(script.Parent.HouseHingeCollider)', 'local Collision = collision')
        source = source.replace('for _, name in names do', 'for _, name in ipairs(names) do')
        source = source.replace('for _, ratio in ratios do', 'for _, ratio in ipairs(ratios) do')
        source = source.replace('for _, axis in {"X", "Y", "Z"} do', 'for _, axis in ipairs({"X", "Y", "Z"}) do')
        source = source.replace('if authoredSize[axis] > 0.00001 then positive += 1 end', 'if authoredSize[axis] > 0.00001 then positive = positive + 1 end')
        lua_prefix = r'''table.freeze=function(t)return t end
local vec_mt={}
function vec_mt.__index(t,k)
    if k=="Magnitude" then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) end
    if k=="Dot" then return function(self,r)return self.X*r.X+self.Y*r.Y+self.Z*r.Z end end
end
function vec_mt.__sub(a,b)return setmetatable({X=a.X-b.X,Y=a.Y-b.Y,Z=a.Z-b.Z},vec_mt)end
function vec_mt.__mul(a,b)if type(a)=="number" then a,b=b,a end return setmetatable({X=a.X*b,Y=a.Y*b,Z=a.Z*b},vec_mt)end
function vec_mt.__add(a,b)return setmetatable({X=a.X+b.X,Y=a.Y+b.Y,Z=a.Z+b.Z},vec_mt)end
Vector3={new=function(x,y,z)return setmetatable({X=x,Y=y,Z=z},vec_mt)end}
CFrame={new=function(v)return {Position=v}end}
local mt={__mul=function(a,b)return b end}
local pivot=setmetatable({PointToObjectSpace=function(_,pos)return pos end},mt)
local parts={}
local collision={Create=function(mesh,name,frame,size)
  local p={Name=name,CFrame=frame,Size=size}
  table.insert(parts,p)
  return p
 end,
 DisableVisual=function(mesh)mesh.CanCollide=false end}
'''
        java = 'local studio=(function()\n' + source + '\nend)()\n'
        names = list(_hinge_rest_anchors(self.windows))
        anchors = _hinge_rest_anchors(self.windows)
        def luaval(x):
            if isinstance(x, str):return repr(x)
            if isinstance(x, (int,float)):return str(x)
            if isinstance(x, list):return '{'+','.join(luaval(v) for v in x)+'}'
            if isinstance(x, dict):return '{'+','.join('['+repr(k)+']='+luaval(v) for k,v in x.items())+'}'
            raise TypeError(x)
        example = f'''local names={luaval(names)}
local anchors={luaval(anchors)}
local bounds={luaval(self.windows['hingeBounds'])}
local placement={luaval(self.windows['authoredPlacement'])}
local bones={{}}
for name,coords in pairs(anchors) do
    bones[name]={{WorldCFrame={{Position=Vector3.new(coords[1]+10.6966,coords[2]-3.25,coords[3]+7.5)}},
        IsA=function(_,kind)return kind=='Bone' end,
        IsDescendantOf=function()return true end}}
end
local mesh={{Name='windows',CanCollide=true,Size=Vector3.new(10,6,9),CollisionGroup='Default'}}
function mesh:FindFirstChild(name)return bones[name] end
studio.Apply(mesh,names,bounds,anchors,false,placement,pivot,{{}},{{collisionFidelity='Box'}})
assert(#parts==4 and not mesh.CanCollide)
for _,p in ipairs(parts) do assert(p.Size.Magnitude>0) end
mesh.Size=Vector3.new(10,6,90)
mesh.CanCollide=true
local hugeOk, hugeErr=pcall(function()
 studio.Apply(mesh,names,bounds,anchors,false,placement,pivot,{{}},{{collisionFidelity='Box'}})
end)
assert(not hugeOk and hugeErr:find('geometry differs drastically'))
mesh.Size=Vector3.new(10,6,9)
local altered={{}}
for k,v in pairs(anchors) do altered[k]=v end
bones[names[2]].WorldCFrame.Position=bones[names[2]].WorldCFrame.Position+Vector3.new(4,0,0)
mesh.CanCollide=true
local ok,errorText=pcall(function()
 studio.Apply(mesh,names,bounds,anchors,false,placement,pivot,{{}},{{collisionFidelity='Box'}})
end)
assert(not ok and errorText:find('published hinge spacing disagrees'))
mesh.CanCollide=false
local before=#parts
studio.Apply(mesh,names,bounds,anchors,false,placement,pivot,{{}},{{collisionFidelity='Box'}})
assert(#parts==before)
print('M817v translation-invariant hinge collision framing PASS')
'''
        with tempfile.TemporaryDirectory() as d:
            test = Path(d) / 'hinge.lua'
            test.write_text(lua_prefix+java+example, encoding='utf-8')
            result = subprocess.run([lua,str(test)],timeout=10,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertIn('PASS',result.stdout)

    def test_studio_sync_passes_same_authored_anchors(self):
        py=(ROOT/'system/control-center/real_estate/studio_sync.py').read_text('utf-8')
        lua=(ROOT/'system/studio-plugin/modules/StudioRealEstateModel.luau').read_text('utf-8')
        self.assertIn("'hingeAnchors':",py)
        self.assertIn('local hingeAnchors = metadata.hingeAnchors',lua)
        self.assertIn('hingeBounds[part], hingeAnchors[part]',lua)


if __name__ == '__main__':
    unittest.main()
