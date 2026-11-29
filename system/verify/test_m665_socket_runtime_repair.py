"""M665 regression: late model identity and generated manifest consistency."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from socket_volume_store import SocketVolumeStore


def text(p): return (ROOT/p).read_text(encoding='utf-8')

class M665(unittest.TestCase):
    def test_actual_identity_subscription(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable')
        s=text('src/client/world/SocketSpatialRegistry.luau')
        block=s[s.index('local function consider(instance)'):s.index('local function flush()')]
        program='''local function signal()
 local s={handlers={}}
 function s:Connect(fn) self.handlers[fn]=true;return {Disconnect=function() self.handlers[fn]=nil end} end
 function s:Fire(...) for fn in pairs(self.handlers) do fn(...) end end
 return s
end
local Workspace={DescendantAdded=signal(),DescendantRemoving=signal(),GetDescendants=function() return {} end}
local identityWatches,owners={},{}
local identityAttributes={Game1RealEstateSlug=true,Game1DecoAssetSlug=true,LandscapeAssetSlug=true}
local started,configurePrompt,removePromptView=false,nil,nil
local Registry={}
local Bindings={Revision=function() return 1 end,Owner=function(i) return i.owner end}
local function removeOwner(o) owners[o]=nil end
local function considerOwner(o) if o and o.valid then owners[o]=true else if o then removeOwner(o) end end end
local function mark(o) end
'''+block+'''
Registry.Start(function() end,function() end)
local model={AttributeChanged=signal(),IsA=function(_,n) return n=="Model" end}
Workspace.DescendantAdded:Fire(model);assert(not owners[model]);assert(identityWatches[model])
model.valid=true;model.AttributeChanged:Fire("Game1RealEstateSlug");assert(owners[model])
model.valid=false;model.AttributeChanged:Fire("Game1RealEstateSlug");assert(not owners[model])
model.valid=true;model.AttributeChanged:Fire("Game1RealEstateSlug");assert(owners[model])
Workspace.DescendantRemoving:Fire(model);assert(not owners[model] and not identityWatches[model]);assert(not next(model.AttributeChanged.handlers))
model.AttributeChanged:Fire("Game1RealEstateSlug");assert(not owners[model])
Workspace.DescendantAdded:Fire(model);assert(owners[model]);assert(identityWatches[model])
print("M665 late identity / removal / re-add subscription: PASS")
'''
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'identity.lua';p.write_text(program);subprocess.run([lua,str(p)],check=True,timeout=10)

    def test_compiled_revision_and_source_consistency(self):
        data=json.loads(text('assets/manifests/socket-volumes.json'))
        actual=text('src/shared/world/SocketVolumeRegistry.luau')
        self.assertEqual(SocketVolumeStore._compiled(data),actual)
        self.assertIn(f'["revision"]={data["revision"]}',actual)
        self.assertIn('Volumes.Revision()',text('src/server/world/HouseSocketService.luau'))
        self.assertIn('Bindings.Revision()',text('src/client/world/SocketSpatialRegistry.luau'))
        self.assertIn('SocketVolumeStore._compiled(socket_data)',text('system/verify/verify.py'))

if __name__=='__main__': unittest.main()
