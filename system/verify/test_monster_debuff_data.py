from copy import deepcopy
from skill_legacy_fixture import legacy_skills
from pathlib import Path
import json,sys,tempfile,unittest
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b
from api import balance as api

class MonsterDebuffData(unittest.TestCase):
    def setUp(self):
        self.base=b.load()
        self.draft=deepcopy(self.base)
        self.row=dict(skillId='skill_poison',castMs=2000,useChancePct=25,applyChancePct=55)
        self.draft['monsterDebuffs']={'monster_0001':[self.row]}
    def test_exact_validation(self):
        b.validate(self.draft)
        for key,vals in {'skillId':['skill_might_d','missing',None], 'castMs':[0,99,30001,1.5,2000.0,True], 'useChancePct':[-1,101,float('nan'),True], 'applyChancePct':[-1,101,None]}.items():
            for value in vals:
                d=deepcopy(self.draft);d['monsterDebuffs']['monster_0001'][0][key]=value
                with self.assertRaises(ValueError): b.validate(d)
        for other in [dict(self.row),dict(self.row,skillId='skill_bleed',useChancePct=76)]:
            d=deepcopy(self.draft);d['monsterDebuffs']['monster_0001'].append(other)
            with self.assertRaises(ValueError): b.validate(d)
        d=deepcopy(self.draft);d['monsterDebuffs']['monster_0999']=d['monsterDebuffs'].pop('monster_0001')
        with self.assertRaises(ValueError): b.validate(d)
        d=deepcopy(self.draft);d['monsterDebuffs']['monster_0001'].append(dict(self.row,skillId='skill_bleed',useChancePct=75))
        b.validate(d)
    def test_migration(self):
        old=deepcopy(self.base);old['schemaVersion']=9;old['skills']=legacy_skills(old['skills']);old.pop('monsterDebuffs')
        new=b.migrate_saved_rarities(old)
        self.assertEqual(new['monsterDebuffs'],{})
        self.assertEqual({k:v for k,v in new.items() if k not in ('schemaVersion','monsterDebuffs','skills')},{k:v for k,v in old.items() if k not in ('schemaVersion','skills')})
    def test_periodic_frequency_schema(self):
        for rate in (.05,.5,1.25,2,10):
            data=deepcopy(self.base);row=next(s for s in data['skills'] if s['effect']=='poison')
            row.update(duration=20,ticksPerSecond=rate,damagePct=1.25)
            b.validate(data)
        for key,values in {'ticksPerSecond':[0,.01,10.01,True,float('nan')],'damagePct':[0,-1,100.1,True,None]}.items():
            for value in values:
                data=deepcopy(self.base);row=next(s for s in data['skills'] if s['effect']=='poison');row[key]=value
                with self.assertRaises(ValueError): b.validate(data)
        data=deepcopy(self.base);row=next(s for s in data['skills'] if s['effect']=='poison')
        row.update(duration=.5,ticksPerSecond=.5)
        with self.assertRaises(ValueError): b.validate(data)
        old=deepcopy(self.base);old['schemaVersion']=10;old['skills']=legacy_skills(old['skills'])
        poison=next(s for s in old['skills'] if s['effect']=='poison');poison['tick']=.5;poison['power']=75
        new=b.migrate_saved_rarities(old);poison=next(s for s in new['skills'] if s['effect']=='poison')
        self.assertEqual(poison['damagePct'],1);self.assertEqual(poison['ticksPerSecond'],2)
        self.assertNotIn('power',poison);self.assertNotIn('tick',poison)
        self.assertEqual(new['monsterDebuffs'],self.base['monsterDebuffs'])
        self.assertEqual(new['monsterLoot'],self.base['monsterLoot'])
        self.assertEqual(b.migrate_saved_rarities(new),new)
    def test_api_roundtrip(self):
        class Store:
            def snapshot(self): return {'items':[]}
        deps={'weapons':Store(),'monsters':Store()}
        base=deepcopy(self.base);base['weaponBindings']={};base['monsterModels']={}
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'gameplay.json';out=Path(tmp)/'registry.luau'
            src.write_text(json.dumps(base),encoding='utf8');out.write_text(b.render(base),encoding='utf8')
            with patch.object(b,'SOURCE',src),patch.object(b,'OUTPUT',out):
                code,initial=api.read('/api/balance',deps);self.assertEqual(code,200)
                draft=deepcopy(initial['balance']);draft['monsterDebuffs']=self.draft['monsterDebuffs']
                req={'balance':draft,'revision':initial['revision']}
                code,result=api.write('/api/balance',lambda:req,deps);self.assertEqual(code,200,result)
                self.assertEqual(b.load()['monsterDebuffs'],draft['monsterDebuffs'])
                self.assertEqual(out.read_text(encoding='utf8'),b.render(draft))
                self.assertEqual(api.write('/api/balance',lambda:req,deps)[0],409)
                self.assertEqual(api.read('/api/balance',deps)[1]['balance']['monsterDebuffs'],draft['monsterDebuffs'])
if __name__=='__main__': unittest.main()
