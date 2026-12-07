"""M784: real target policy with Lua doubles and both direct movement consumers."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / 'src/server/monster'


def read(name):
    return (BASE / name).read_text(encoding='utf-8')


class MeleeApproachM784(unittest.TestCase):
    def test_range_and_obstacles(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable; Studio acceptance still required')
        policy = re.sub(r': (?:Model|BasePart|Vector3|number|boolean|any)\??(?=[,\)\s])', '', read('MonsterTargetPolicy.luau'))
        policy = policy.replace('return if root and root:IsA("BasePart") then root else rootOf(model)', 'return (root and root:IsA("BasePart")) and root or rootOf(model)')
        policy = policy.replace('(if agent.targetAllowed then agent.targetAllowed(agent, root.Position) else DeathChase.AllowsPosition(agent.model, root.Position))', '((agent.targetAllowed and agent.targetAllowed(agent, root.Position)) or (not agent.targetAllowed and DeathChase.AllowsPosition(agent.model, root.Position)))')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'policy.lua'
            path.write_text(policy, encoding='utf-8')
            run = subprocess.run([lua, str(ROOT / 'system/verify/melee_approach_m784.lua'), str(path)], capture_output=True, text=True, timeout=15)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)

    def test_both_direct_consumers_keep_recovery_goals(self):
        legacy = read('MonsterChaseNavigation.luau')
        experimental = read('MonsterExperimentalNavigation.luau')
        direct = legacy.split('local function issueDirectMove(', 1)[1].split('local function rebuildPath(', 1)[0]
        self.assertIn('agent.humanoid:MoveTo(TargetPolicy.DirectChaseGoal(agent, destination))', direct)
        self.assertIn('Budget.Request(agent, agent.root, destination)', legacy)
        self.assertIn('Geometry.HeadObstacle(foot,height,goal,reach,ray)', experimental)
        self.assertIn('if not state.plan then\n        movePoint=movePoint+(TargetPolicy.DirectChaseGoal(agent,destination)-destination)', experimental)
        self.assertIn('move(agent,state,movePoint,movementSpeed(state,speed),now)', experimental)
        self.assertIn('if action == "AttackActive" then', read('MonsterAIService.luau'))

    def test_scope_and_no_new_queries_or_loop(self):
        policy = read('MonsterTargetPolicy.luau')
        self.assertEqual(policy.count('Workspace:Raycast('), 1)
        self.assertIn('and meleeObstacleClear(agent, target)', policy)
        self.assertIn('return withinAttackRange(agent, target) and hasLineOfSight(agent, target)', policy)
        goal = policy.split('local function directChaseGoal(', 1)[1].split('local function allowsTarget(', 1)[0]
        for token in ('agent.returning', 'not agent.target', '"Game1MnpcKind") ~= "Monster"', '"MonsterCombatType") ~= "melee"', 'attackRadius(agent)', 'VERTICAL_TOLERANCE'):
            self.assertIn(token, goal)
        for token in ('Raycast', 'Heartbeat', 'MoveTo', 'Instance.new', 'task.', 'SetAttribute'):
            self.assertNotIn(token, goal)


if __name__ == '__main__':
    unittest.main()
