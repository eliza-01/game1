import json, tempfile, sys, unittest
from pathlib import Path
from urllib.parse import urlsplit
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import fishing
from api.mechanics import route
class Fishing(unittest.TestCase):
    def test_live_contract(self):
        fishing.verify(ROOT)
        data=fishing.load(ROOT)
        status, payload=route(urlsplit('/api/mechanics/fishing-settings'))
        self.assertEqual(status,200)
        self.assertEqual(payload['settings'],data)
        self.assertEqual(payload['limits'],fishing.LIMITS)
        self.assertEqual(set(payload['animationTiming']),{'fly','wait','control','pull','end'})
        self.assertLessEqual(data['TugCountMin'],data['TugCountMax'])
        self.assertLessEqual(data['FirstBiteDelayMinMs'],data['FirstBiteDelayMaxMs'])
        self.assertNotIn('TugCount',data)
        self.assertNotIn('FirstBiteDelayMs',data)
        self.assertIn('NextCastDelayMs',data)
        self.assertNotIn('CastDelayMs',data)
        self.assertTrue(0 <= data['CatchChancePercent'] <= 100)  # authored value, not a fixed default
    def test_catch_table_is_live_catalog(self):
        table=fishing.catch_table(ROOT)
        status,payload=route(urlsplit('/api/mechanics/fishing-settings'))
        self.assertEqual(status,200)
        self.assertEqual(payload['catchTable'],table)
        self.assertEqual([r['grade'] for r in table['rods']],['D','D','C','B','A','S','S+','SS','SS+','SSS','SSS+'])
        self.assertEqual([r['requiredLevel'] for r in table['rods'][:2]],[1,10])
        self.assertEqual([r['maxTier'] for r in table['rods']],[1,2,3,4,5,6,6,6,6,6,6])
        self.assertEqual([len(t['species']) for t in table['tiers']],[3,4,3,3,4,3])
        self.assertEqual({fish['itemId'] for t in table['tiers'] for fish in t['species']},set(range(74,94)))
        self.assertEqual([r['itemId'] for r in table['rods']],list(range(63,74)))
    def test_validation_and_compare_swap(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp)
            data=fishing.load(ROOT)
            for path,text in [(fishing.SOURCE,json.dumps(data)),(fishing.OUTPUT,fishing.compiled(data))]:
                p=root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text,encoding='utf-8')
            changed={**data,'TugCountMin':2,'TugCountMax':4,'FirstBiteDelayMinMs':1000,'FirstBiteDelayMaxMs':3000}
            self.assertEqual(fishing.save(changed,data,root),changed)
            fishing.verify(root)
            with self.assertRaisesRegex(ValueError,'changed elsewhere'): fishing.save(data,data,root)
            with self.assertRaises(ValueError): fishing.save({**changed,'TugCountMin':0},changed,root)
            with self.assertRaises(ValueError): fishing.save({**changed,'TugCountMin':5},changed,root)
            with self.assertRaises(ValueError): fishing.save({**changed,'FirstBiteDelayMaxMs':999},changed,root)
            with self.assertRaises(ValueError): fishing.save({**changed,'FirstBiteDelayMinMs':1000.5},changed,root)
            with self.assertRaises(ValueError): fishing.save({**changed,'FirstBiteDelayMaxMs':30001},changed,root)
            self.assertEqual(fishing.load(root),changed)
            fishing.verify(root)
            with self.assertRaises(ValueError): fishing.save({**changed,'CommonWeight':0},changed,root)
            with self.assertRaises(ValueError): fishing.save({**changed,**{'Quality'+str(i)+'Weight':0 for i in range(1,6)}},changed,root)
if __name__=='__main__':
    if len(sys.argv)>1 and sys.argv[1]=='--catch-table':
        print(json.dumps(fishing.catch_table(ROOT),ensure_ascii=True))
    elif len(sys.argv)>1 and sys.argv[1]=='--browser':
        from unittest.mock import patch
        from api.mechanics import write
        root=Path(sys.argv[2])
        method,path=sys.argv[3:5]
        if not (root/fishing.SOURCE).exists():
            data=fishing.load(ROOT)
            for name,text in [(fishing.SOURCE,json.dumps(data)),(fishing.OUTPUT,fishing.compiled(data))]:
                dest=root/name;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_text(text,encoding='utf-8')
        original_load,original_save=fishing.load,fishing.save
        with patch.object(fishing,'load',side_effect=lambda target=root:original_load(target)), patch.object(fishing,'save',side_effect=lambda values,expected:original_save(values,expected,root)):
            result=route(urlsplit(path)) if method=='GET' else write(path,lambda:json.load(sys.stdin),{})
        fishing.verify(root)
        print(json.dumps(result,ensure_ascii=True))
    else:
        unittest.main()
