from pathlib import Path
import unittest, shutil, subprocess, json
ROOT=Path(__file__).resolve().parents[2]
def src(path): return (ROOT/path).read_text(encoding='utf-8')
class SharedAttackAndBlend(unittest.TestCase):
    def run_lua(self,path):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,path],cwd=ROOT,check=True,timeout=10)
    def test_executor(self): self.run_lua('system/verify/actor_attack_executor_m701.lua')
    def test_paired_fade(self): self.run_lua('system/verify/native_player_lower_track_m696.lua')
    def test_shared_runtime_boundary(self):
        npc=src('src/server/npc/NpcCombatAIService.luau');monster=src('src/server/monster/MonsterAttackExecutor.luau');core=src('src/server/actor/ActorAttackExecutor.luau')
        self.assertIn('Executor.Begin(agent, target, row, percent, timing',npc)
        self.assertIn('Executor.Begin(agent, target, row, resolved.animationSpeedPercent, resolved',monster)
        self.assertIn('Timeline.ResolveForDuration',monster)
        for adapter in (npc,monster):
            self.assertNotIn('DamageService.Apply(',adapter)
            self.assertNotIn('RunService.Heartbeat',adapter)
        self.assertEqual(core.count('DamageService.Apply('),1)
        self.assertIn('policy.target.AttackStillConnects(agent, target)',core)
        self.assertIn('if agent.attackSerial == serial then Executor.ClearPursuit',core)
        self.assertIn('MonsterNavigationDispatch',npc)
        self.assertIn('Navigation.NavigateTo(agent, targetRoot.Position, Navigation.RunSpeedStuds(agent))',npc)
        self.assertNotIn('ActorChaseNavigator',npc)
        self.assertIn('targetAllowed = function',npc)
        self.assertIn('timing = AttackTiming.Resolve',npc)
        timing=src('src/server/actor/ActorAttackTiming.luau')
        self.assertIn('duration*.5',timing)
        self.assertIn('agent.presentation.AttackLength',npc)
        self.assertIn('Config.ResolveRuntime',timing)
        self.assertNotIn('ContinueAttack',npc+src('src/server/npc/NpcAnimationService.luau'))
    def test_death_single_physical_owner(self):
        monster=src('src/server/monster/MonsterDeathLifecycle.luau');npc=src('src/server/npc/NpcSpawnerService.luau');core=src('src/server/actor/ActorDeathPhysics.luau')
        self.assertIn('DeathPhysics.Lock(model, entry.navigationRoot)',monster)
        self.assertLess(npc.index('NpcCombatAIService.Unbind(entity)',npc.index('entry.dying = true')),npc.index('DeathPhysics.Lock(entity, entry.root)'))
        self.assertLess(npc.index('DeathPhysics.Lock(entity, entry.root)'),npc.index('entry.presentation.BeginDeath()'))
        self.assertIn('root.Anchored = true',core);self.assertIn('Collision.MakePhantom(model)',core)
        self.assertNotIn('CFrame',core)
    def test_fade_is_paired_and_no_scheduler(self):
        blend=src('src/client/character/animation/NativePlayerLocomotionBlend.luau');native=src('src/client/character/animation/NativePlayerLowerTrack.luau');controller=src('src/client/character/animation/CharacterAnimationController.luau')
        self.assertIn('Blend.Seconds = .15',blend)
        self.assertIn('pair.base:AdjustWeight(weight, 0)',blend);self.assertIn('pair.lower:AdjustWeight(weight, 0)',blend)
        self.assertIn('current.weight / total',blend);self.assertIn('pair.startWeight + (pair.goal - pair.startWeight) * progress',blend)
        self.assertNotIn(':AdjustWeight(goal, fade)',blend)
        self.assertIn('base.Speed * lower.Length / base.Length',blend)
        self.assertIn('nativeContext.selectBase(nextTrack, slot, playbackScale)',controller)
        self.assertIn('rotations and Blend.Rotation(rotations) or firstRotation',native)
        for token in ('Heartbeat:Connect','PreSimulation:Connect','PreAnimation:Connect','LoadAnimation','GetDescendants','Clone('):
            self.assertNotIn(token,blend)
