"""M755a.1: exercise actual Extra Range preview handlers with Lua engine doubles."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class ExtraRangePreviewTest(unittest.TestCase):
    def test_preview_edit_and_lifecycle(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        source = (ROOT / 'system/studio-plugin/modules/StudioExtraRange.luau').read_text(encoding='utf-8')
        validation = source[source.index('local function integer('):source.index('function Range.Install(')]
        handlers = source[source.index('    local function clearZones()'):source.index('    full:GetPropertyChangedSignal("Text")')]
        code = '''
local Range={}
local core={}
local game={GetService=function(_,name) assert(name=='CoreGui');return core end}
local function instance(class)
    local obj={ClassName=class}
    function obj:IsA(name) return self.ClassName==name or (self.ClassName=='Part' and name=='BasePart') end
    function obj:Destroy() self.destroyed=true end
    return obj
end
Instance={new=instance}
local V={};V.__index=V
function V.__add(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
Vector3={new=function(x,y,z) return setmetatable({X=x,Y=y,Z=z},V) end}
CFrame={identity={}}
UDim2={fromScale=function(x,y) return {X=x,Y=y} end}
table.clear=function(t) for k in pairs(t) do t[k]=nil end end
local current=instance('Part');current.Size=Vector3.new(10,2,20)
local part=current
local folder=instance('Folder');part.Parent=folder
local kind='part'
local full,hide={Text='180'},{Text='100'}
local yellowBar,previewStatus={},{}
local yellow,red='yellow','red'
local showZones=true
local widget={Enabled=true}
local running=false
local run={IsRunning=function() return running end}
local previews={}
''' + validation + handlers + '''
graph();assert(#previews==1 and previews[1].Size.X==210)
local first=previews[1]
hide.Text='200';graph()
assert(first.destroyed and #previews==1 and previews[1].Size.X==410)
assert(previews[1].DoubleSided and previews[1].AlwaysOnTop and previews[1].Transparency==0.75)
assert(previews[1].Parent==core and previews[1].Archivable==false)
-- Temporary invalid pair must not erase the other valid boundary.
kind='water';full.Text='200';hide.Text='100';graph()
assert(#previews==2 and previewStatus.Visible and not Range.Validate(kind,full.Text,hide.Text))
assert(previews[1].Color3==red and previews[2].Color3==yellow and previews[2].ZIndex>previews[1].ZIndex)
hide.Text='';graph();assert(#previews==1 and previews[1].Color3==yellow and previewStatus.Visible)
hide.Text='1000';graph();assert(#previews==2 and not previewStatus.Visible and yellowBar.Size.X==0.2)
full.Text='invalid';graph();assert(#previews==1 and previews[1].Color3==red and previewStatus.Visible)
-- Point effect follows spherical bounds, including the 100 -> 200 edit.
current=instance('PointLight');current.Parent=part
function current:FindFirstAncestorWhichIsA(name) assert(name=='BasePart');return part end
kind='light';hide.Text='100';graph();assert(#previews==1 and previews[1].Radius==100)
hide.Text='200';graph();assert(#previews==1 and previews[1].Radius==200 and previews[1].DoubleSided)
showZones=false;graph();assert(#previews==0)
showZones=true;widget.Enabled=false;graph();assert(#previews==0)
widget.Enabled=true;running=true;graph();assert(#previews==0)
running=false;graph();assert(#previews==1)
clearZones();assert(#previews==0)
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'preview.lua'
            path.write_text(code, encoding='utf-8')
            result = subprocess.run([lua, str(path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
