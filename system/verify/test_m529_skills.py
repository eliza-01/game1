from copy import deepcopy
from pathlib import Path
import json, math, sys, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b, skill_balance as s

def read(path): return (ROOT/path).read_text(encoding='utf8')

class SkillCatalogue(unittest.TestCase):
    def setUp(self): self.data=b.load()
    def test_catalogue_projection(self):
        self.assertEqual(self.data['schemaVersion'],13)
        self.assertGreaterEqual(len(self.data['monsters']),70)
        self.assertEqual({x['effect'] for x in self.data['skills']},s.DEBUFFS|s.BUFFS|s.PASSIVE_BUFFS)
        self.assertEqual(b.render(self.data),b.OUTPUT.read_text(encoding='utf8'))
    def test_reject_invalid_references_and_bounds(self):
        for mutate in [lambda d:d["skills"][0].update(duration=float("nan")),lambda d:d["skills"][0].update(tick=0),lambda d:d["skills"][0].update(cooldown=1),lambda d:d["skills"].append(deepcopy(d["skills"][0])),lambda d:d.update(skilledMonsters=[]),lambda d:d["test"].update(skilledEnabled=True),lambda d:d["rules"].update(monsterCastSeconds=.7)]:
            d=deepcopy(self.data);mutate(d)
            with self.assertRaises(ValueError): b.validate(d)
    def test_silence_is_not_basic_attack_penalty(self):
        attack=read('src/server/combat/AttackService.luau')
        self.assertNotIn('SkillSilenced',attack)
        self.assertIn('SkillStunned',attack)
        self.assertIn('pending.stunEpoch',attack)
        self.assertIn('session.stunEpoch',attack)
    def test_runtime_and_ui_contracts(self):
        effects=read('src/server/combat/SkillEffects.luau');self.assertIn('Damage.Apply(source,target,amount,false,true)',effects)
        self.assertIn('state[effect] and not canRefresh then return false',effects)
        self.assertIn('active[target] ~= state',effects)
        self.assertNotIn('Skills.OnHit',read('src/server/monster/MonsterAttackExecutor.luau'))
        self.assertNotIn('Special.TryBegin',read('src/server/monster/MonsterAttackExecutor.luau'))
        self.assertIn('SkillMoveMultiplier',read('src/client/character/MovementController.luau'))
        self.assertIn('t.y + 1024',read('src/server/dev/GameplayTestLoadout.luau'))
        self.assertNotIn('Skilled · GP',read('src/server/dev/GameplayTestLayout.luau'))
        self.assertNotIn('skilled-monsters-editor',read('system/control-center/static/skill-editor.js'))
        self.assertNotIn('resolvedSkilledMonsters',read('system/control-center/api/balance.py'))

if __name__=='__main__':unittest.main()
