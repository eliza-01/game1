from copy import deepcopy
from pathlib import Path
import sys,unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance,skill_balance as s
class GradedBuffs(unittest.TestCase):
    def test_exact_profiles_and_defaults(self):
        data=game_balance.load();rows={r['id']:r for r in data['skills']}
        self.assertEqual(len([r for r in rows.values() if r['effect'] in s.BUFFS]),50)
        for effect in s.BUFF_EFFECTS:
            base=rows[s.buff_id(effect,'D')]
            for i,grade in enumerate(s.GRADES):
                row=rows[s.buff_id(effect,grade)]
                self.assertEqual((row['minLevel'],row['maxLevel']),s.GRADE_BOUNDS[grade])
                self.assertAlmostEqual(row['power'],base['power']*1.2**i,delta=.00501)
        self.assertEqual(rows['skill_haste_d']['power'],20)
    def test_migration_preserves_d_and_other_rows(self):
        data=game_balance.load();old=deepcopy(data)
        old['skills']=[r for r in old['skills'] if r['effect'] not in s.BUFFS or (r.get('grade')=='D' and r['effect']!='haste')]
        for r in old['skills']:
            if r['effect'] in s.BUFFS:
                for key in ('grade','minLevel','maxLevel'):del r[key]
                if r['effect']=='might':r['power']=23
        restored=game_balance.migrate_saved_rarities(old)
        self.assertEqual(next(r for r in restored['skills'] if r['id']=='skill_might_d')['power'],23)
        self.assertEqual(next(r for r in restored['skills'] if r['id']=='skill_might_c')['power'],27.6)
        self.assertEqual(restored['monsters'],old['monsters'])
        self.assertEqual([r for r in restored['skills'] if r['effect'] in s.DEBUFFS],[r for r in old['skills'] if r['effect'] in s.DEBUFFS])
        self.assertEqual(s.migrate_graded_buffs(deepcopy(restored)),restored)
    def test_grade_change_invalid(self):
        for field,value in [('grade','B'),('minLevel',9),('maxLevel',20),('effect','wind')]:
            draft=game_balance.load();next(r for r in draft['skills'] if r['id']=='skill_haste_c')[field]=value
            with self.assertRaises(ValueError):game_balance.validate(draft)
