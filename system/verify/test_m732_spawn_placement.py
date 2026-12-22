"""M732: live placement gesture, independent rings and removal of zone aggro."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import test_m560_studio_monster_spawns as fixtures
from monster_spawn_store import MonsterSpawnStore

ROOT = Path(__file__).resolve().parents[2]
COMMANDS = 'system/studio-plugin/modules/StudioActorSpawnCommands.luau'
FORM = 'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau'


def read(path):
    return (ROOT / path).read_text(encoding='utf8')


class SpawnPlacement(unittest.TestCase):
    setUp = fixtures.StudioSpawnTests.setUp

    def test_existing_zone_migration_preserves_current_data_and_backup(self):
        saved = self.store.studio_apply(self.payload)['record']
        saved2 = self.store.studio_apply({**self.payload, 'spawnId': 'spawn-987654321abc', 'deathChase': True})['record']
        manifest = self.store._load()
        for row in manifest['records'].values():
            row['aggroRadiusStuds'] = 1 if row['spawnId'] == saved['spawnId'] else 0
        self.store.manifest_path.write_text(json.dumps(manifest), encoding='utf8')
        original = self.store.manifest_path.read_bytes()
        balance = self.source.read_bytes()
        self.store = MonsterSpawnStore(self.root, self.models, self.store.animations, self.store.bridge)
        self.assertEqual(self.store.manifest_path.with_suffix('.m732.backup.json').read_bytes(), original)
        for row in manifest['records'].values():
            row.pop('aggroRadiusStuds')
        self.assertEqual(self.store._load(), manifest)
        self.assertNotIn('aggroRadiusStuds', self.store.registry_path.read_text())
        self.assertEqual(self.source.read_bytes(), balance)
        migrated = self.store.manifest_path.read_bytes()
        MonsterSpawnStore(self.root, self.models, self.store.animations, self.store.bridge)
        self.assertEqual(self.store.manifest_path.read_bytes(), migrated)
        self.assertEqual(self.store.manifest_path.with_suffix('.m732.backup.json').read_bytes(), original)
        self.assertEqual({r['spawnId'] for r in self.store.studio_catalog()['records']}, {saved['spawnId'], saved2['spawnId']})

    def test_all_zone_write_and_read_paths(self):
        saved = self.store.studio_apply({**self.payload, 'aggroRadiusStuds': 1})['record']
        self.assertNotIn('aggroRadiusStuds', saved)
        before = self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()
        update = dict(spawnId=saved['spawnId'], expectedUpdatedAtUtc=saved['updatedAtUtc'])
        with self.assertRaises(ValueError):
            self.store.database_update({'updates': [{**update, 'changes': {'aggroRadiusStuds': 30}}]})
        self.assertEqual(before, (self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()))
        result = self.store.database_update({'updates': [{**update, 'changes': {'spawnRadius': 25, 'homeRadiusStuds': 90}}]})['records'][0]
        self.assertEqual((result['spawnRadius'], result['homeRadiusStuds']), (25, 90))
        for obj in (result, self.store.studio_catalog()['records'][0], self.store._load()['records'][saved['spawnId']]):
            self.assertNotIn('aggroRadiusStuds', obj)
        self.assertNotIn('aggroRadiusStuds', self.store.registry_path.read_text())
        rows = [r for g in self.store.studio_catalog()['species'] for r in g['levels']]
        self.assertEqual(next(r for r in rows if r['id'] == self.toad['id'])['aggroRadiusStuds'], self.toad['aggroRadiusStuds'])

    def test_wiring(self):
        form = read(FORM)
        self.assertNotIn('aggroRadiusStuds', form)
        self.assertIn('placement.Update(draft)', form)
        self.assertIn('input:GetPropertyChangedSignal("Text")', form)
        self.assertIn('Cancel placement · Esc', form)
        self.assertIn('if draft.position and not placement then', form)
        self.assertIn('placement = markers.Place(current, function(point, reason)', form)
        self.assertRegex(form, r'if point then\s+draft\.position, draft\.yawDegrees = point\.position, point\.yawDegrees')
        self.assertIn('old.Cancel()', form)
        self.assertIn('plugin.Unloading:Connect(function()', form)
        self.assertIn('visibilityListener:Disconnect()', form)
        commands = read(COMMANDS)
        self.assertIn('CylinderHandleAdornment', commands)
        self.assertIn('setZoneRing(point, "HomeLeashRing", home', commands)
        self.assertIn('if data.deathChase then 0 else', commands)
        self.assertIn('if not preview or kind == "npc" then Selection:Set', commands)
        self.assertIn('input.KeyCode == Enum.KeyCode.Escape', commands)
        self.assertNotIn('task.wait', commands.split('local function beginMonsterPlacement', 1)[1].split('local function handleMonsterSpawn', 1)[0])
        self.assertIn('CylinderHandleAdornment', read('system/studio-plugin/modules/StudioMarkerVisibility.luau'))
        ui = read('system/control-center/static/game-balance.js')
        zone = ui.split('const body=table([\'Monster · LVL\'', 1)[1].split('async function showSpawnZone', 1)[0]
        self.assertNotIn('aggroRadiusStuds', zone)
        self.assertIn("key==='aggroRadiusStuds'", ui)
        runtime = read('src/server/monster/MonsterInitialAttributes.luau')
        self.assertNotIn('record.aggroRadiusStuds', runtime)
        self.assertIn('balance.aggroRadiusStuds else behavior.aggroRadiusStuds', runtime)
        target = read('src/server/monster/MonsterTargetPolicy.luau')
        self.assertIn('PlayerSpatialIndex.Query(agent.root.Position, closestDistance)', target)
        self.assertIn('horizontalDistance(agent.root.Position, targetRoot.Position)', target)
        self.assertIn('HomeLeash.Outside(agent.spawnCenter, position', read('src/server/monster/MonsterDeathChasePolicy.luau'))

    def test_actual_placement_gesture_with_doubles(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable; Studio verification still required')
        source = read(COMMANDS)
        gesture = 'local function beginMonsterPlacement' + source.split('local function beginMonsterPlacement', 1)[1].split('local function handleMonsterSpawn', 1)[0]
        gesture = gesture.replace('local chosen = if position then Vector3.new(position.x, position.y, position.z)\n            elseif mouse.Target then mouse.Hit.Position else Vector3.zero', 'local chosen = position and Vector3.new(position.x, position.y, position.z) or (mouse.Target and mouse.Hit.Position or Vector3.zero)')
        prelude = '''
local function signal()
    local s={handlers={}}
    function s:Connect(fn)
        local c={active=true,fn=fn}; table.insert(self.handlers,c)
        function c:Disconnect() self.active=false end
        return c
    end
    function s:Fire(...)
        for _,c in ipairs(self.handlers) do if c.active then c.fn(...) end end
    end
    return s
end
function table.clone(t) local r={} for k,v in pairs(t) do r[k]=v end return r end
local Vector3={new=function(x,y,z) return {X=x,Y=y,Z=z} end}
Vector3.zero=Vector3.new(0,0,0)
local mouse={Target=true,Hit={Position=Vector3.new(10,2,20)}, Move=signal(),Button1Down=signal()}
local plugin={Deactivation=signal(),active=false}
function plugin:GetMouse() return mouse end
function plugin:Activate() self.active=true end
function plugin:Deactivate() self.active=false; self.Deactivation:Fire() end
local Enum={KeyCode={Escape='esc'}}
local UserInputService={InputBegan=signal()}
local runChanged=signal()
local run={running=false,GetPropertyChangedSignal=function() return runChanged end,IsRunning=function(self) return self.running end}
local services={RunService=run}
local current,created= nil,0
local function createMonsterSpawnMarker(data,state,kind)
    created=created+1
    current={Parent=true,position=data.position,radius=data.spawnRadius}
    function current:Destroy() self.Parent=nil end
    return current
end
local function moveMonsterSpawnMarker(m,p,yaw) m.position=p; m.yaw=yaw end
local function updateMonsterZone(m,d) m.radius=d.spawnRadius; m.home=d.homeRadiusStuds; m.death=d.deathChase end
local function monsterSpawnCameraYaw() return 45 end
'''
        scenarios = '''
local draft={spawnId='spawn-123456789abc',spawnRadius=15,homeRadiusStuds=150}
local results={}
local function finish(point,reason) table.insert(results,{point=point,reason=reason}) end
local session=beginMonsterPlacement(draft,finish)
assert(plugin.active and #results==0 and draft.position==nil)
mouse.Hit.Position=Vector3.new(30,2,40); mouse.Move:Fire()
draft.spawnRadius=25; draft.homeRadiusStuds=80; session.Update(draft)
assert(created==1 and current.position.X==30 and current.radius==25 and current.home==80)
draft.deathChase=true; session.Update(draft); assert(current.death)
UserInputService.InputBegan:Fire({KeyCode=Enum.KeyCode.Escape},true)
assert(#results==1 and results[1].point==nil and not current.Parent and not plugin.active and draft.position==nil)
mouse.Button1Down:Fire(); session.Cancel(); assert(#results==1)
draft.position={x=1,y=2,z=3}; draft.yawDegrees=90
session=beginMonsterPlacement(draft,finish)
mouse.Hit.Position=Vector3.new(50,5,60); mouse.Button1Down:Fire()
assert(#results==2 and results[2].point.position.x==50 and results[2].point.yawDegrees==45)
assert(draft.position.x==1 and not plugin.active and current.Parent)
session=beginMonsterPlacement(draft,finish); plugin:Deactivate()
assert(#results==3 and not current.Parent and not plugin.active)
session=beginMonsterPlacement(draft,finish); run.running=true; runChanged:Fire()
assert(#results==4 and not current.Parent and not plugin.active)
for _,s in ipairs({mouse.Move,mouse.Button1Down,plugin.Deactivation,UserInputService.InputBegan,runChanged}) do
    for _,c in ipairs(s.handlers) do assert(not c.active) end
end
print('M732 gesture: live update, Esc, click, deactivation, Play and cleanup OK')
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'gesture.lua'
            path.write_text(prelude + gesture + scenarios, encoding='utf8')
            subprocess.run([lua, str(path)], check=True, timeout=10)

    def test_actual_target_acquisition_follows_monster_root(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable')
        source = read('src/server/monster/MonsterTargetPolicy.luau')
        policy = 'local function acquireNearestTarget' + source.split('local function acquireNearestTarget', 1)[1].split('local function withinAttackRange', 1)[0]
        policy = policy.replace('(agent: any): Model?', '(agent)').replace('local closest: Model? =', 'local closest =')
        radius = 'local function aggroRadius' + source.split('local function aggroRadius', 1)[1].split('local function attackRadius', 1)[0]
        radius = radius.replace('(agent: any): number', '(agent)')
        harness = """
local function finite(n, fallback) return tonumber(n) or fallback end
local function rootOf(character) return character.root end
local function horizontalDistance(a,b) return math.sqrt((a.X-b.X)^2+(a.Z-b.Z)^2) end
local function targetIsValid(character) return character.valid end
local function allowsTarget(agent,character) return character.allowed end
local function position(x,z) return {X=x,Z=z} end
local nearSpawn={root={Position=position(3,0)},valid=true,allowed=true}
local nearMonster={root={Position=position(105,0)},valid=true,allowed=true}
local outside={root={Position=position(104,0)},valid=true,allowed=false}
local all={{Character=nearSpawn},{Character=nearMonster},{Character=outside}}
local queried=nil
local PlayerSpatialIndex={Query=function(center,r) queried=center; return all end}
local agent={root={Position=position(100,0)},spawnCenter=position(0,0),model={GetAttribute=function(_,key) if key=='MonsterAggroRadius' then return 10 end end}}
"""
        check = """
assert(acquireNearestTarget(agent)==nearMonster and queried==agent.root.Position)
agent.root.Position=position(0,0)
assert(acquireNearestTarget(agent)==nearSpawn and queried==agent.root.Position)
agent.root.Position=position(50,0)
assert(acquireNearestTarget(agent)==nil)
print('M732 target acquisition: monster position, not spawn center, controls aggro')
"""
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'target.lua'
            path.write_text(harness + radius + policy + check, encoding='utf8')
            subprocess.run([lua, str(path)], check=True, timeout=10)
