"""Target lock wiring; Studio smoke exercises real Vector3/LOS checks."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def source(path):
    return (ROOT / path).read_text(encoding='utf8')


class MonsterTargetLock(unittest.TestCase):
    def test_monster_and_npc_use_shared_rigid_goal(self):
        tracker = source('src/server/actor/ActorFacingTracker.luau')
        normal = source('src/server/actor/ActorAttackExecutor.luau')
        npc = source('src/server/npc/NpcCombatAIService.luau')
        self.assertIn('rigid: boolean?', tracker)
        self.assertIn('align.RigidityEnabled = rigid == true', tracker)
        self.assertIn('updateGoal(entry, targetRoot)', tracker)
        self.assertIn('updateGoal(active[model], targetRoot)', tracker)
        self.assertEqual(tracker.count('RunService.Heartbeat:Connect(step)'), 1)
        self.assertNotIn('root.CFrame =', tracker)
        self.assertIn('Facing.Track(agent.model, agent.root, agent.humanoid, target, policy.target.RootOf, true)', normal)
        self.assertIn('Executor.Begin(agent, target, row, percent, timing, AttackMovement, AttackPolicy', npc)
        self.assertIn('target = TargetPolicy', npc)
        self.assertNotIn('NormalHitConnects =', npc)
        self.assertIn('Facing.Stop(agent.model)', normal)

    def test_normal_hit_retains_live_checks_and_single_damage_owner(self):
        policy = source('src/server/monster/MonsterTargetPolicy.luau')
        hit = policy.split('local function attackStillConnects', 1)[1].split('\nend', 1)[0]
        self.assertNotIn('LookVector', hit)
        self.assertNotIn('ATTACK_ARC_DEGREES', policy)
        self.assertIn('if not withinAttackRange(agent, target) then return false end', hit)
        self.assertIn('return hasLineOfSight(agent, target)', hit)
        distance = policy.split('local function withinAttackRange', 1)[1].split('\nend', 1)[0]
        for check in ('not targetIsValid(target)', 'not allowsTarget(agent, target)', 'delta.Magnitude > attackRadius(agent)', '> VERTICAL_TOLERANCE'):
            self.assertIn(check, distance)
        committed = policy.split('local function committedAttackConnects',1)[1].split('\nend',1)[0]
        self.assertNotIn('withinAttackRange',committed)
        for check in ('targetIsValid','allowsTarget','hasLineOfSight'):self.assertIn(check,committed)
        normal = source('src/server/actor/ActorAttackExecutor.luau')
        self.assertIn('policy.NormalHitConnects',normal)
        hit = normal.split('task.delay(hitTime, function()', 1)[1].split('task.delay(duration, function()', 1)[0]
        self.assertIn('if not valid(agent, target, serial) then return end', hit)
        self.assertIn('agent.target == target', normal)
        self.assertLess(hit.index('policy.target.AttackStillConnects'), hit.index('DamageService.Apply'))
        self.assertEqual(hit.count('DamageService.Apply('), 1)

    def test_no_unused_shadow_facing_state(self):
        for name in ('MonsterAIService', 'MonsterAttackExecutor', 'MonsterAgentLifecycle'):
            self.assertNotIn('agent.facing', source(f'src/server/monster/{name}.luau'))
            self.assertNotIn('FaceDirection', source(f'src/server/monster/{name}.luau'))


if __name__ == '__main__':
    unittest.main()
