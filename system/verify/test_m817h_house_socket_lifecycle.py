"""M817h: exercise real event/refresh functions, not just string presence."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import re

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/server/world/HouseSocketService.luau'


class HouseSocketLifecycleM817h(unittest.TestCase):
    def test_event_driven_house_lifecycle(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua unavailable; native Roblox remains NOT_RUN')
        source = SOURCE.read_text(encoding='utf-8')
        # Execute actual event handlers, watch/refresh/repair and cleanup.
        start = min(source.index('    local function needsRepair('), source.index('    local function scheduleRefresh('))
        callbacks = source[start:source.index('    local function snapshot()', start)]
        handlers = source[source.index('    Workspace.DescendantAdded:Connect'):source.index('    Players.PlayerRemoving:Connect')]
        clear = source[source.index('local function clear(house: Model)'):source.index('local function register(house: Model)')]
        code = clear + callbacks + handlers
        code = code.replace('local connections: {RBXScriptConnection}', 'local connections')
        code = re.sub(r': (?:Model|Entry|boolean\?|boolean|RefreshRequest)(?=[,) =\n])', '', code)
        code = code.replace('for _, record in cooldown do', 'for _, record in pairs(cooldown) do')
        for expr in ('entry.connections', 'entry.generated', 'connections', 'Contract.Definitions', 'Contract.ForAnchors(anchors,authored)', 'options'):
            code = code.replace('in '+expr+' do', 'in ipairs('+expr+') do')
        code = code.replace('if definition.role == "elevator" then Elevator.Options(entry.sockets, name) else {}', '(definition.role == "elevator" and Elevator.Options(entry.sockets, name) or {})')
        program = r'''
local queue, eventDepth = {}, 0
task={defer=function(fn)table.insert(queue,fn)end}
local function flush()
 local count=0
 while #queue>0 do
  count=count+1;assert(count<20,"refresh feedback loop")
  table.remove(queue,1)()
 end
 return count
end
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[fn]=true;return {Disconnect=function()self.handlers[fn]=nil end}end
 function s:Fire(...)
  eventDepth=eventDepth+1
  local copy={};for fn in pairs(self.handlers) do table.insert(copy,fn) end
  for _,fn in ipairs(copy)do if self.handlers[fn]then fn(...)end end
  eventDepth=eventDepth-1
 end
 return s
end
local Workspace={DescendantAdded=signal(),DescendantRemoving=signal()}
local function object(kind,name,parent)
 local o={Name=name,Parent=parent,attrs={},signals={},AncestryChanged=signal()}
 function o:IsA(k)return kind==k end
 function o:IsDescendantOf(root)local n=self.Parent;while n do if n==root then return true end;n=n.Parent end;return false end
 function o:GetAttributeChangedSignal(k)if not self.signals[k]then self.signals[k]=signal()end;return self.signals[k]end
 function o:FindFirstChild(k)return self.prompts and self.prompts[k]end
 return o
end
local registered,refreshQueued,watchedRoots,cooldown={},{},{},{}
local house=object('Model','house',Workspace);house.valid=true
local function socket()
 local s=object('Attachment','chest_01_socket',house)
 s.prompts={Game1HouseInteraction=true,Game1HouseInteractionAlternate=true}
 return s
end
house.anchor=socket()
local Contract={Definitions={{name='chest_01_socket',role='chest',interact=true}}}
function Contract.ForAnchors()return Contract.Definitions end
function Contract.Get(n)if n=='chest_01_socket'then return Contract.Definitions[1]end end
local Discovery={}
function Discovery.IsPotentialHouseRoot(m)return m==house end
function Discovery.IsHouse(m)return m==house and m.valid and m:IsDescendantOf(Workspace)end
function Discovery.OwnerOf(i)local n=i.Parent;while n do if Discovery.IsHouse(n)then return n end;n=n.Parent end end
local Volumes={Anchors=function(h)return {chest_01_socket=h.anchor}end,Definition=function()return {sockets={chest_01_socket=true}}end}
local Elevator={Options=function()return {}end}
local function hasDoorLock()return false end
local loads,unloads=0,0
local Chest={Unregister=function(h)
 assert(eventDepth==0,'cleanup ran inside hierarchy signal')
 unloads=unloads+1
 if h.chest then Workspace.DescendantRemoving:Fire(h.chest);h.chest.Parent=nil;h.chest=nil end
end}
local Door={Cleanup=function()end};local Fireplace={Unregister=function()end};local PadlockVisuals={Clear=function()end}
local function safeRegister(h)
 assert(eventDepth==0,'register ran inside hierarchy signal')
 if not Discovery.IsHouse(h) or registered[h] then return end
 loads=loads+1
 registered[h]={sockets={chest_01_socket=h.anchor},connections={},generated={}}
 h.chest=object('Model','chest_01',h)
 Workspace.DescendantAdded:Fire(h.chest)
 Workspace.DescendantAdded:Fire(object('Attachment','chest_01_hinge_socket',h.chest))
 Workspace.DescendantAdded:Fire(object('Attachment','chest_01_padlock_socket',h.chest))
 Workspace.DescendantAdded:Fire(object('Model','padlock_02',h.chest))
end
''' + code + r'''
-- Startup reconciliation is outside the signal. The mounted chest itself
-- must not enqueue a refresh of its own parent (the original M817g bug).
watchRoot(house);safeRegister(house)
assert(#queue==0,'runtime chest mount scheduled its parent for rebind')
house.Parent=nil;house.AncestryChanged:Fire();flush();assert(not registered[house])
loads,unloads=0,0;house.Parent=Workspace
-- A house can arrive after startup. Registration occurs outside the event.
Workspace.DescendantAdded:Fire(house);assert(loads==0);flush()
assert(loads==1 and unloads==0 and registered[house]);local first=house.chest
-- Runtime props/direct child models are not authoring topology changes.
for _,name in ipairs({'chest_01','padlock_02','firewood_01','cooking_pot_01','decor'})do
 local prop=object('Model',name,house);Workspace.DescendantAdded:Fire(prop);Workspace.DescendantRemoving:Fire(prop)
end
assert(#queue==0 and house.chest==first)
-- Structural notification without a changed anchor does not reset state.
Workspace.DescendantAdded:Fire(object('Model','DoorAssembly',house));flush()
assert(loads==1 and unloads==0 and house.chest==first)
-- Actual late/replaced socket: one deferred rebuild for the event burst.
local old=house.anchor;Workspace.DescendantRemoving:Fire(old);old.Parent=nil
house.anchor=socket();Workspace.DescendantAdded:Fire(house.anchor);Workspace.DescendantAdded:Fire(house.anchor)
assert(#queue==1);flush();assert(loads==2 and unloads==1 and house.chest~=first)
-- Real identity changes force a rebind even if anchors did not change.
Workspace.DescendantAdded:Fire(object('Model','HouseRig',house))
house:GetAttributeChangedSignal('Game1RealEstateSlug'):Fire();assert(#queue==1);flush()
assert(loads==3 and unloads==2)
-- Losing identity unregisters. Restoring it registers without a new scan.
house.valid=false;house:GetAttributeChangedSignal('Game1RealEstateTemplate'):Fire();flush();assert(not registered[house] and unloads==3)
house.valid=true;house:GetAttributeChangedSignal('Game1RealEstateTemplate'):Fire();flush();assert(loads==4 and registered[house])
-- Root removal cancels queued rebind and defers all mutation.
Workspace.DescendantAdded:Fire(object('Model','HouseRig',house));house.Parent=nil;house.AncestryChanged:Fire()
assert(registered[house] and unloads==3);flush();assert(not registered[house] and unloads==4 and not watchedRoots[house])
-- Re-entry before deferred cleanup preserves the existing state and watcher.
house.Parent=Workspace;Workspace.DescendantAdded:Fire(house);flush();assert(loads==5)
local mounted=house.chest;house.Parent=nil;house.AncestryChanged:Fire();house.Parent=Workspace;Workspace.DescendantAdded:Fire(house);flush()
assert(loads==5 and unloads==4 and house.chest==mounted and watchedRoots[house])
print('M817h real refresh / cleanup / event handlers: PASS')
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'lifecycle.lua'
            path.write_text(program, encoding='utf-8')
            subprocess.run([lua, str(path)], check=True, timeout=15)

    def test_no_synchronous_ancestry_cleanup_or_runtime_model_rebind(self):
        source = SOURCE.read_text(encoding='utf-8')
        register = source[source.index('local function register(house: Model)'):source.index('function Service.Reconcile()')]
        self.assertNotIn('house.AncestryChanged:Connect', register)
        self.assertIn('if not registered[model] then scheduleRefresh(model) end', source)
        self.assertIn('descendant.Name == "HouseRig" or descendant.Name == "DoorAssembly"', source)
        self.assertLess(source.index('for _, connection in entry.connections do connection:Disconnect() end'), source.index('Chest.Unregister(house)'))
        self.assertNotIn('RunService.Heartbeat', source)


if __name__ == '__main__':
    unittest.main()
