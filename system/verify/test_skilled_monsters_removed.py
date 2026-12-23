import json,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b
from api import balance
class RemovedSkilled(unittest.TestCase):
    def test_projection_and_shared_catalog(self):
        data=b.load()
        self.assertEqual(data['schemaVersion'],13)
        self.assertGreaterEqual(len(data['monsters']),70)
        self.assertEqual(len(data['skills']),10)
        self.assertTrue(all('gold' not in row for row in data['monsters']))
        self.assertTrue(all(k not in data for k in ('skilledMonsters','resolvedSkilledMonsters')))
        self.assertNotIn('skilledEnabled',data['test'])
        self.assertNotIn('monsterCastSeconds',data['rules'])
        self.assertNotIn('resolvedSkilledMonsters',b.render(data))
        class Store:
            def snapshot(self): return {'items':[]}
        response=balance.snapshot({'weapons':Store(),'monsters':Store()})
        self.assertNotIn('resolvedSkilledMonsters',response)
        self.assertEqual(response['balance']['skills'],data['skills'])
    def test_no_runtime_or_editor_branches(self):
        for name in ('MonsterSkillCast','MonsterSkills'):
            self.assertFalse((ROOT/'src/server/monster'/f'{name}.luau').exists())
        needles=('SkilledMonsters','skilledMonsters','skilledEnabled','MonsterSkillCaster','MonsterSkillCast','MonsterSkills','specialCast','monsterCastSeconds','skilled-monsters-editor')
        for folder,pattern in (('src','*.luau'),('system/control-center/static','*.js')):
            for file in (ROOT/folder).rglob(pattern):
                if file.stat().st_size>500000: continue
                text=file.read_text(encoding='utf-8')
                for needle in needles: self.assertNotIn(needle,text,file)
        shared=(ROOT/'src/server/combat/SkillEffects.luau').read_text(encoding='utf-8')
        self.assertIn('Effects.Apply',shared)
        layout=(ROOT/'src/server/dev/GameplayTestLayout.luau').read_text(encoding='utf-8')
        self.assertNotIn('skilled',layout.lower())
        plan=(ROOT/'src/server/dev/GameplayGuidedPlan.luau').read_text(encoding='utf-8')
        self.assertIn('for i=1,3',plan)
        self.assertNotIn('skilled',plan.lower())
if __name__=='__main__': unittest.main()
