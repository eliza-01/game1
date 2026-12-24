"""Fishing rods are noncombat, grade labels consolidate before S."""
import sys
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.economy_catalog import EconomyCatalog
from services import tool_profiles
from services.item_catalog import normalize
class Tools(unittest.TestCase):
    def test_grade_policy(self):
        expected={1:'D',5:'D',10:'D',15:'D',20:'C',25:'C',30:'B',35:'B',40:'A',45:'A',50:'S',55:'S+',60:'SS',65:'SS+',70:'SSS',75:'SSS+'}
        self.assertEqual({i:EconomyCatalog._grade(i)[0] for i in expected},expected)
        self.assertEqual(EconomyCatalog._grade(55),('S+',50))
        self.assertEqual(EconomyCatalog._grade(1),('D',1))
        self.assertEqual(EconomyCatalog._grade(10),('D',10))
        self.assertEqual(EconomyCatalog._grade(19),('D',10))
    def test_profile_catalog(self):
        profiles=tool_profiles.load(ROOT)
        self.assertEqual(len(profiles),11)
        grade_codes={EconomyCatalog._balance_view(p)['grade']['code'] for p in profiles.values()}
        self.assertEqual(grade_codes,{'D','C','B','A','S','S+','SS','SS+','SSS','SSS+'})
        for row in profiles.values():
            self.assertEqual(set(row),{'id','type','level'})
            self.assertNotIn('damage',EconomyCatalog._balance_view(row))
        store=EconomyCatalog(ROOT,None)
        for profile in profiles:
            store._check_profile_kind({'kind':'tool','balanceId':profile})
            with self.assertRaises(ValueError):
                store._check_profile_kind({'kind':'weapon','balanceId':profile})
if __name__=='__main__': unittest.main()
