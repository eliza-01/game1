"""M526 schema, zone geometry/ownership and independent player cap."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import game_balance as b
from services import balance_patch_logs as logs


def read(path):
    return (ROOT / path).read_text(encoding='utf8')


class MonsterTypes(unittest.TestCase):
    def test_two_complete_branches(self):
        data = b.load()
        self.assertEqual(data['schemaVersion'], 13)
        self.assertEqual(len(data['levels']), 35)
        for kind, offset in [('melee', 0), ('ranged', 35)]:
            rows = [r for r in data['monsters'][:70] if r['type'] == kind]
            self.assertEqual([r['level'] for r in rows], list(range(1, 36)))
            self.assertEqual([r['id'] for r in rows], [f'monster_{i:04d}' for i in range(1+offset, 36+offset)])
        for field, value in [('level', 2), ('type', 'ranged'), ('attackRange', 0), ('attackRange', 101)]:
            draft = deepcopy(data)
            draft['monsters'][0][field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                b.validate(draft)
        draft = deepcopy(data)
        draft['monsters'][37]['attackRange'] = 7
        with self.assertRaises(ValueError): b.validate(draft)
        draft = deepcopy(data)
        draft['monsters'][35]['combatType'] = 'magic'
        with self.assertRaisesRegex(ValueError, 'Invalid monster combat type'): b.validate(draft)
        self.assertEqual([(r['id'], r['type'], r['combatType']) for r in data['monsters'] if 'combatType' in r],
                         [('monster_0036','ranged','melee'), ('monster_0037','ranged','melee')])
        draft = deepcopy(data)
        draft['monsterModels']['monster_0036'] = 'gremlin'
        self.assertEqual(b.validate(draft)['monsterModels']['monster_0036'], 'gremlin')
        self.assertTrue(any(r['patch'] == 526 for r in logs.load()['entries']))

    def test_player_cap_and_selection(self):
        self.assertIn('Balance.MaxLevel = #Registry.levels', read('src/shared/balance/Balance.luau'))
        self.assertIn('level > Balance.MaxLevel', read('src/server/dev/GameplayTestLoadout.luau'))
        ui = read('src/client/dev/GameplayTestController.luau')
        self.assertIn('Balance.ResolveMonsterCombat(entry)', ui)
        self.assertIn('table.insert(monsterChoices[combatType], entry)', ui)
        self.assertIn('monsterChoices[monsterType][monsterIndex[monsterType]]', ui)
        self.assertIn('monsterId=selectedMonster().id', ui)
        service = read('src/server/dev/GameplayTestService.luau')
        self.assertIn('Balance.Monster(request.monsterId)', service)
        self.assertIn('startGroup(s, monster, request.count)', service)
        self.assertIn('Arena.Warp(character, s.layout.hub,true)', service)

    def test_isolation_gates_all_target_transitions(self):
        policy = read('src/server/monster/MonsterTargetPolicy.luau')
        ai = read('src/server/monster/MonsterAIService.luau')
        attack = read('src/server/monster/MonsterAttackExecutor.luau')
        self.assertIn('Isolation.Allows(agent.model, target)', policy)
        self.assertIn('distance <= closestDistance and targetIsValid(character) and allowsTarget(agent, character)', policy)
        self.assertIn('not allowsTarget(agent, target)', policy)
        self.assertIn('TargetPolicy.AllowsTarget(agent, agent.target)', ai)
        self.assertIn('not TargetPolicy.AllowsTarget(agent, attacker)', ai)
        shared = read('src/server/actor/ActorAttackExecutor.luau')
        self.assertIn('local ranged = Retreat.IsRanged(agent.model)', attack)
        self.assertIn('Executor.Begin(agent, target, row, resolved.animationSpeedPercent, resolved, movement, Policy, remaining, ranged)', attack)
        self.assertIn('target = TargetPolicy', attack)
        self.assertIn('if not ranged then maintainPursuit(agent, target, serial, movement, policy) end', shared)
        self.assertIn('policy.target.AttackStillConnects(agent, target)', shared)
        self.assertIn('Balance.ResolveMonsterCombat(balance, meleeOnly)', read('src/server/monster/MonsterInitialAttributes.luau'))
        self.assertNotIn("Approach.Allows", policy)
        self.assertNotIn("IsStationary", ai)


if __name__ == '__main__': unittest.main()
