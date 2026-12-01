"""M728: actual scheduler/grid/index/visual modules under deterministic doubles."""
from pathlib import Path
import json, re, shutil, subprocess, tempfile, unittest
ROOT = Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

def adapt_visual(source):
    source = re.sub(r'^export type State = \{[^}]*\}\n', '', source, flags=re.M)
    source = re.sub(r'^export type State = [^\n]*\n', '', source, flags=re.M)
    source = re.sub(r'([\w]+): (?:Model|State|MeshPart|Bone|string|number)\??(?=[,) =])', r'\1', source)
    source = re.sub(r'\): (?:State|MeshPart|boolean)\??\n', ')\n', source)
    source = source.replace('if model:GetAttribute("Game1WindmillDoorOpen") == true then OPEN_ANGLE else 0', '(model:GetAttribute("Game1WindmillDoorOpen") == true and OPEN_ANGLE or 0)')
    source = source.replace('if open then OPEN_ANGLE else 0', '(open and OPEN_ANGLE or 0)')
    source = source.replace('if open then fraction else 1 - fraction', 'open and fraction or 1 - fraction')
    source = source.replace('for _, child in model:GetDescendants() do', 'for _, child in ipairs(model:GetDescendants()) do')
    return source

class SpatialActivityM728(unittest.TestCase):
    def lua(self):
        binary=shutil.which('texlua') or shutil.which('lua')
        if not binary: self.skipTest('standalone Lua unavailable; Studio acceptance required')
        return binary

    def test_actual_scheduler_and_proximity_wake(self):
        subprocess.run([self.lua(),'system/verify/ai_spatial_wake_m728.lua'],cwd=ROOT,check=True,timeout=20)

    def test_world_index_and_windmill(self):
        with tempfile.TemporaryDirectory() as tmp:
            paths=[]
            for name in ('WindmillRotorVisual','WindmillDoorVisual'):
                path=Path(tmp)/(name+'.lua'); path.write_text(adapt_visual(read('src/client/world/'+name+'.luau')),encoding='utf-8'); paths.append(str(path))
            subprocess.run([self.lua(),'system/verify/world_spatial_m728.lua',*paths],cwd=ROOT,check=True,timeout=20)

    def test_policy_wiring(self):
        self.assertTrue(json.loads(read('assets/manifests/options.json'))['monsterAi']['adaptiveLod']['enabled'])
        scheduler=read('src/server/actor/ActorAIScheduler.luau')
        self.assertEqual(scheduler.count('RunService.Heartbeat:Connect'),1)
        self.assertLess(scheduler.index('pcall(sleeping.Observe'),scheduler.index('pcall(queue.Pump'))
        self.assertIn('Demand.WakeRadius(agent)',scheduler)
        self.assertIn('sleeping:Remove(agent)',scheduler)
        wake=read('src/server/actor/ActorSpatialWake.luau')
        self.assertNotIn('pairs(self.entries)',wake)
        self.assertIn('self.grid:QueryRadius(x, z, self.playerReach(player))',wake)
        self.assertIn('MonsterAggroRadius',read('src/server/monster/MonsterAgentLifecycle.luau'))
        orb=read('src/client/world/BoneOrbController.luau')
        self.assertEqual(orb.count('CollectionService:GetTagged(TAG)'),1)
        self.assertNotIn('GetTagged',orb.split('local function rescan()',1)[1].split('local function animate()',1)[0])
        self.assertIn('GetInstanceRemovedSignal(TAG):Connect(forgetMarker)',orb)
        sway=read('src/client/world/LandscapeSwayController.luau')
        self.assertNotIn('GetDescendants',sway.split('local function scanNearby()',1)[1].split('scanNearby =',1)[0])
        self.assertIn('folder.DescendantAdded:Connect(discover)',sway)
        self.assertIn('folder.DescendantRemoving:Connect(forget)',sway)
        wind=read('src/client/world/WindmillVisualController.luau')
        self.assertIn('1 / 30, 0.25',wind)
        self.assertNotIn('pairs(entries)',wind)
        self.assertIn('stopIfIdle()',wind)
        for path in ('src/client/world/WorldEffectAnchorIndex.luau','src/server/actor/ActorSpatialWake.luau'):
            self.assertIn('SpatialEnvelopeGrid',read(path))

if __name__=='__main__': unittest.main()
