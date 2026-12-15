"""Exercise the actual house dispatcher and lock/action policy with controlled time."""
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORLD = ROOT / 'src/server/world'


class M802c(unittest.TestCase):
    def test_actual_dispatch(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua interpreter unavailable')
        source = (WORLD / 'HouseSocketService.luau').read_text(encoding='utf-8')
        block = source[source.index('local function hasDoorLock('):source.index('local function clear(')]
        # Narrow Luau -> Lua adaptation; the production dispatcher/control flow
        # and all state transitions below are executed, not reimplemented.
        block = re.sub(r': (?:Model|Entry|Player|string|boolean|any|Instance\?)', '', block)
        block = block.replace('for _, option in Elevator.Options(entry.sockets, name) do', 'for _, option in ipairs(Elevator.Options(entry.sockets, name)) do')
        block = block.replace('doorAction = if key == "E" then primary else alternate', 'if key == "E" then doorAction = primary else doorAction = alternate end')
        block = block.replace('if key=="E" then "Game1HouseInteraction" else "Game1HouseInteractionAlternate"', 'key=="E" and "Game1HouseInteraction" or "Game1HouseInteractionAlternate"')
        block = block.replace('local current: InteractionCooldown', 'local current')
        block = block.replace('if RunService:IsStudio() then "Дверь недоступна: " .. reason else "Дверь недоступна"', '(RunService:IsStudio() and "Дверь недоступна: " .. reason or "Дверь недоступна")')
        lock = (WORLD / 'HousePadlockService.luau').read_text(encoding='utf-8')
        lock = lock.replace('local RunService = game:GetService("RunService")', 'local RunService = {IsStudio=function() return true end}')
        lock = re.sub(r': (?:Model|Player|boolean|string\?|\(boolean, string\))', '', lock).replace('typeof(', 'type(')
        constant = re.search(r'local INTERACTION_COOLDOWN = [\d.]+', source).group()
        program = '''
table.freeze=function(t) return t end
local DoorActions=assert(loadfile(arg[1]))()
local Padlock=(function()
'''+lock+'''
end)()
local name="door_01_hinge_socket"
local cooldown,registered={},{}
local t=0
local os={clock=function() return t end}
local RunService={IsStudio=function() return true end}
local feedback={FireClient=function() end}
local Contract={Get=function(n) return {role=n==name and "door" or n,interact=true} end,HasPadlock=function(s) return s.mount~=nil end}
local Volumes={Definition=function(h) return h.authored end,Allows=function(h,n,p,o,d) return o=="valid" end}
local function rootPosition(p) return p.alive and {} or nil end
local Door={IsMoving=function(h) return h.moving end,Toggle=function(h)
 assert(not h.moving and not h.attrs.Game1PadlockAttached)
 h.moving=true;h.door.attrs.Game1DoorOpen=not h.door.attrs.Game1DoorOpen;h.toggles=h.toggles+1;return true,"ok"
end}
local PadlockVisuals={SetAttached=function() end,Clear=function() end}
local Elevator={Options=function() return {{key="E"}} end,Move=function() return true,"ok" end}
local Fireplace={Interact=function(h) h.fire=h.fire+1 end}
local function obj(kind)
 local o={attrs={}}
 function o:IsA(k) return k==kind end
 function o:GetAttribute(k) return self.attrs[k] end
 function o:SetAttribute(k,v) self.attrs[k]=v end
 return o
end
'''+constant+'\n'+block+'''
local function fixture(locked)
 local h=obj("Model");h.door=obj("Model");h.door.attrs.Game1DoorPivotMode="rigid_model"
 h.attrs.Game1PadlockAttached=locked;h.authored={sockets={[name]={}}};h.toggles=0;h.fire=0
 function h:FindFirstChild(n) return n=="DoorAssembly" and self.door or nil end
 local function socket()
  local s=obj("Attachment");s.E=obj("ProximityPrompt");s.F=obj("ProximityPrompt");s.E.Enabled=true;s.F.Enabled=true
  function s:FindFirstChild(n) return n=="Game1HouseInteraction" and self.E or self.F end
  function s:IsDescendantOf(o) return o==h end
  return s
 end
 local e={sockets={[name]=socket(),mount={},fireplace=socket()}};registered[h]=e;updateDoorPrompts(e,h)
 return h
end
local function player() local p=obj("Player");p.alive=true;return p end
local function invoke(h,p,k,origin,n) handleInteraction(h,n or name,p,k,origin or "valid",{}) end
local h=fixture(true);local p=player()
-- Initial request is accepted even at clock zero.
invoke(h,p,"E");assert(not h.attrs.Game1PadlockAttached and h.toggles==0)
-- Unrelated door, fireplace, alternate lock, invalid geometry: still blocked.
t=.01;local other=fixture(false);invoke(other,p,"E");assert(other.toggles==0)
invoke(h,p,"E","valid","fireplace");assert(h.fire==0)
invoke(h,p,"F");assert(not h.attrs.Game1PadlockAttached)
invoke(h,p,"E","invalid");assert(h.toggles==0)
-- Same actor and same door can unlock and open at a 10ms gap.
invoke(h,p,"E");assert(h.toggles==1 and h.moving and h.door.attrs.Game1DoorOpen)
assert(cooldown[p].unlockedHouse==nil)
-- While moving, even after 450ms, no reversal.
t=.5;invoke(h,p,"E");assert(h.toggles==1)
h.moving=false;updateDoorPrompts(registered[h],h);t=.51;invoke(h,p,"E");assert(h.toggles==2)
-- Closing still has normal throttle and no lock attachment while moving.
h.moving=false;updateDoorPrompts(registered[h],h);t=.52;invoke(h,p,"F");assert(not h.attrs.Game1PadlockAttached)
t=1;invoke(h,p,"F");assert(h.attrs.Game1PadlockAttached)
t=1.01;invoke(h,p,"E");assert(h.attrs.Game1PadlockAttached)
-- Failed key check does not grant bypass, even if another player unlocks.
local failed=player();failed.attrs.Game1HouseTestKeyOwned=false
local h2=fixture(true);t=2;invoke(h2,failed,"E");assert(h2.attrs.Game1PadlockAttached and not cooldown[failed].unlockedHouse)
local q=player();invoke(h2,q,"E");assert(not h2.attrs.Game1PadlockAttached)
t=2.01;invoke(h2,failed,"E");assert(h2.toggles==0)
invoke(h2,q,"E");assert(h2.toggles==1)
-- Invalid life/spatial checks never grant a bypass.
local dead=player();dead.alive=false;local h3=fixture(true);invoke(h3,dead,"E");assert(h3.attrs.Game1PadlockAttached and cooldown[dead]==nil)
print("M802c actual dispatch: unlock/open, rate limit, geometry, keys, movement, multiplayer PASS")
'''
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'dispatch.lua'
            path.write_text(program, encoding='utf-8')
            subprocess.run([lua, str(path), str(WORLD / 'HouseDoorActions.luau')], check=True, timeout=15)

    def test_lifecycle_and_validation_order(self):
        s = (WORLD / 'HouseSocketService.luau').read_text(encoding='utf-8')
        self.assertLess(s.index('Volumes.Allows(house,name,pos,origin,direction)'), s.index('local followsUnlock'))
        self.assertIn('if ok and doorAction.icon == "LockOpen" then', s)
        self.assertIn('if record.unlockedHouse == house then record.unlockedHouse = nil end', s)
        self.assertIn('Players.PlayerRemoving:Connect(function(player) cooldown[player] = nil end)', s)
        self.assertIn('local DURATION = 0.42', (WORLD / 'HouseDoorService.luau').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
