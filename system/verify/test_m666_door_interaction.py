"""Door registration owns both state actions. Exercise actual policy and lock service with Lua doubles."""
import copy
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from socket_volume_store import TYPES, SocketVolumeStore, validate, read_document

DOOR = 'door_01_handle_inside_socket'
LOCK = 'door_01_padlock_01_inside_socket'

def read(p): return (ROOT/p).read_text(encoding='utf-8')

class M666(unittest.TestCase):
    def test_actual_door_actions_and_lock_transitions(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua interpreter unavailable')
        service = read('src/server/world/HouseSocketService.luau')
        helper = re.search(r'local function hasDoorLock\(.*?\nend', service, re.S).group()
        helper = helper.replace('(house: Model, entry: Entry): boolean', '(house, entry)')
        contract = read('src/shared/world/HouseSocketContract.luau')
        mounts = re.search(r'Contract.PadlockSockets = .*?\nend', contract, re.S).group()
        mounts = mounts.replace('(sockets: {[string]: any}): boolean', '(sockets)').replace('in Contract.PadlockSockets do', 'in ipairs(Contract.PadlockSockets) do')
        lock = read('src/server/world/HousePadlockService.luau')
        lock = lock.replace('local RunService = game:GetService("RunService")', 'local RunService = {IsStudio=function() return true end}')
        lock = re.sub(r': (?:Model|Player|boolean|\(boolean, string\))', '', lock).replace('typeof(', 'type(')
        script = '''table.freeze=function(t) return t end
local DoorActions=assert(loadfile(arg[1]))()
local Contract={}
local Volumes={Definition=function(h) return h.authored end}
'''+mounts+'\n'+helper+'\nlocal Padlock=(function()\n'+lock+'\nend)()\n'+'''
local key="door_01_handle_inside_socket"
local mount="door_01_padlock_01_inside_socket"
local house={attrs={},authored={sockets={}}}
function house:GetAttribute(n) return self.attrs[n] end
function house:SetAttribute(n,v) self.attrs[n]=v end
local player={attrs={}}
player.GetAttribute=house.GetAttribute;player.SetAttribute=house.SetAttribute
local entry={sockets={[key]={},[mount]={}}}
local open,moving=false,false
local function actions()
 local enabled=hasDoorLock(house,entry)
 return DoorActions.Resolve(open,moving,enabled,Padlock.IsAttached(house,enabled))
end
local function check(e,f)
 local a,b=actions()
 assert((a and a.icon or nil)==e, 'unexpected primary')
 assert((b and b.icon or nil)==f, 'unexpected alternate')
end
local function invoke(which)
 local a,b=actions();local action=which=="E" and a or which=="F" and b
 if not action then return false end
 if action.kind=="lock" then return Padlock.Toggle(house,player,hasDoorLock(house,entry),open,moving) end
 open=not open;return true
end
-- No Door authoring: the actual visual mount cannot enable a lock.
assert(not hasDoorLock(house,entry));Padlock.Ensure(house,hasDoorLock(house,entry),open);assert(house.attrs.Game1PadlockAttached==nil)
-- Exactly one registered Door; no separate lock record exists.
house.authored.sockets[key]={};assert(hasDoorLock(house,entry))
Padlock.Ensure(house,hasDoorLock(house,entry),open);check("LockClosed",nil)
player:SetAttribute(Padlock.TestKeyAttribute,false)
assert(not invoke("E"));check("LockClosed",nil);assert(not invoke("F"))
player:SetAttribute(Padlock.TestKeyAttribute,true)
assert(invoke("E"));check("DoorClosed","LockOpen")
assert(invoke("E"));check("DoorOpen",nil);assert(not invoke("F"))
moving=true;check(nil,nil);assert(not invoke("E"));assert(not invoke("F"));moving=false
assert(invoke("E"));check("DoorClosed","LockOpen")
assert(invoke("F"));check("LockClosed",nil)
assert(invoke("E"));check("DoorClosed","LockOpen")
-- A lockless door is still functional. Removing a mount cannot create a ghost action.
entry.sockets[mount]=nil;check("DoorClosed",nil);assert(not invoke("F"));assert(invoke("E"));check("DoorOpen",nil)
-- No independent mount action, including outside-only real mounts: one state.
entry.sockets["door_01_padlock_01_outside_socket"]={};assert(hasDoorLock(house,entry))
-- An initially open assembly must never receive a freshly attached lock.
house.attrs.Game1PadlockAttached=nil;Padlock.Ensure(house,hasDoorLock(house,entry),true);assert(house.attrs.Game1PadlockAttached==false);check("DoorOpen",nil)
house.authored.sockets[key]=nil;assert(not hasDoorLock(house,entry))
print("M666 actual doorway policy + key and lock state transitions: PASS")
'''
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)/'door.lua'; path.write_text(script, encoding='utf-8')
            subprocess.run([lua,str(path),str(ROOT/'src/server/world/HouseDoorActions.luau')],check=True,timeout=15)

    def test_no_separate_lock_authoring_and_no_manifest_mutation(self):
        self.assertIn(DOOR, TYPES['real_estate'])
        self.assertNotIn(LOCK, TYPES['real_estate'])
        path = ROOT/'assets/manifests/socket-volumes.json'
        data = read_document(path)
        actual = path.read_bytes()
        fixture = {'groups':{},'sockets':{DOOR:{'anchor':'door_01_hinge_socket','group':'$plot',
                    'use':{'frame':[0,0,0,1,0,0,0,1,0,0,0,1],'size':[5,5,5]},
                    'aim':{'frame':[0,0,0,1,0,0,0,1,0,0,0,1],'size':[4,5,.2]}}}}
        self.assertEqual(validate('real_estate',fixture),fixture)
        stale=copy.deepcopy(fixture);stale['sockets'][LOCK]=copy.deepcopy(fixture['sockets'][DOOR])
        with self.assertRaisesRegex(ValueError,'Unknown action'):validate('real_estate',stale)
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);mf=root/'assets/manifests/socket-volumes.json';mf.parent.mkdir(parents=True)
            generated=root/'src/shared/world/SocketVolumeRegistry.luau';generated.parent.mkdir(parents=True)
            mf.write_bytes(actual)
            SocketVolumeStore(root,{})
            self.assertEqual(mf.read_bytes(),actual)
            self.assertEqual(generated.read_text(encoding='utf-8'),SocketVolumeStore._compiled(data))
            old=copy.deepcopy(data);old['records']['real_estate']['example']=stale;mf.write_text(json.dumps(old))
            with self.assertRaisesRegex(ValueError,'Unknown action'):read_document(mf)
        self.assertEqual(path.read_bytes(),actual)

    def test_runtime_mounts_and_one_dispatch_geometry(self):
        contract=read('src/shared/world/HouseSocketContract.luau')
        for name in [LOCK,'door_01_padlock_01_outside_socket']:
            row=next(l for l in contract.splitlines() if f'name = "{name}"' in l)
            self.assertIn('role = "padlock_mount"',row);self.assertIn('interact = false',row)
        service=read('src/server/world/HouseSocketService.luau')
        self.assertNotIn('definition.role == "padlock"',service)
        self.assertNotIn('hasRegisteredPadlock',service)
        self.assertNotIn('door_01_padlock_01_inside_socket',service)
        self.assertIn('if definition.interact and authored and authored.sockets[definition.name]',service)
        self.assertIn('Padlock.Ensure(house, hasDoorLock(house, entry), doorAssembly',service)
        self.assertIn('doorAction = if key == "E" then primary else alternate',service)
        self.assertIn('applyDoorAction(socket:FindFirstChild("Game1HouseInteraction"), primary)',service)
        self.assertLess(service.index('Volumes.Allows(house,name,pos,origin,direction)'),service.index('Padlock.Toggle(house, player'))
        self.assertIn('PadlockVisuals.SetAttached(house, entry.sockets, locked)',service)
        self.assertNotIn(LOCK,read('system/studio-plugin/modules/StudioSocketVolumeAuthoring.luau'))
        self.assertNotIn(LOCK,read('src/shared/world/SocketVolumeFrames.luau'))
        self.assertIn('read_document(ROOT',read('system/verify/verify.py'))

if __name__ == '__main__': unittest.main()
