"""Monster loot strict schema, CAS and registered item lifecycle."""
from copy import deepcopy
from skill_legacy_fixture import legacy_skills
from pathlib import Path
from threading import RLock
from types import SimpleNamespace
from unittest.mock import patch
import json,sys,tempfile,unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b
from services.economy_catalog import EconomyCatalog
from api import balance as api
class Store:
    def __init__(self,rows): self.rows=rows;self.lock=RLock()
    def snapshot(self): return {'items':self.rows,'options':{'runtimeProjectionReady':True}}
class LootData(unittest.TestCase):
    def setUp(self):
        self.data=b.load();self.assertEqual(self.data['schemaVersion'],13)
        self.row={'itemId':1,'min':1,'max':3,'chancePct':100}
        self.base=deepcopy(self.data);self.base['weaponBindings']={};self.base['monsterModels']={}
        self.deps={'weapons':Store([]),'monsters':Store([]),'items':Store([
          {'id':1,'slug':'wood','retired':False,'kind':'material','subtype':'raw'},
          {'id':2,'slug':'stone','retired':False,'kind':'material','subtype':'raw'},
          {'id':3,'slug':'obsolete','retired':True,'kind':'material','subtype':'raw'},
          {'id':4,'slug':'gold','retired':False,'kind':'currency','subtype':'stack'},
          {'id':5,'slug':'ref','retired':False,'kind':'currency','subtype':'wallet'},
          {'id':61,'slug':'gold','retired':False,'kind':'currency','subtype':'stack'}])}
    def draft(self):
        d=deepcopy(self.base);d['monsterLoot']={'monster_0001':[deepcopy(self.row)]};return d
    def test_structure_and_boundaries(self):
        for chance in [0,0.01,50,100]:
            d=self.draft();d['monsterLoot']['monster_0001'][0]['chancePct']=chance;b.validate(d)
        for key,val in [('itemId',0),('itemId',1.0),('itemId',True),('min',0),('max',10000),('min',1.0),('max',True),('chancePct',-0.1),('chancePct',100.1),('chancePct',float('nan')),('chancePct',True)]:
            d=self.draft();d['monsterLoot']['monster_0001'][0][key]=val
            with self.assertRaises(ValueError,msg=(key,val)):b.validate(d)
        d=self.draft();d['monsterLoot']['monster_0001'][0].update(min=5,max=4)
        with self.assertRaises(ValueError):b.validate(d)
        d=self.draft();d['monsterLoot']['monster_0001'].append(deepcopy(self.row))
        with self.assertRaises(ValueError):b.validate(d)
        d=self.draft();d['monsterLoot']['monster_0999']=d['monsterLoot'].pop('monster_0001')
        with self.assertRaises(ValueError):b.validate(d)
        for val in [None,{},'x']:
            d=self.draft();d['monsterLoot']['monster_0001']=val
            with self.assertRaises(ValueError):b.validate(d)
    def test_explicit_legacy_migration(self):
        old=deepcopy(self.base);old['schemaVersion']=6;old['skills']=legacy_skills(old['skills']);old.pop('monsterLoot');old.pop('monsterDebuffs');saved=deepcopy(old)
        with self.assertRaises(ValueError):b.validate(old)
        d=b.migrate_saved_rarities(old)
        self.assertEqual(old,saved);self.assertEqual(d['monsterLoot'],{});self.assertEqual(d['schemaVersion'],13)
        self.assertEqual(b.migrate_saved_rarities(d),d);b.validate(d)
    def test_retired_profiles_are_removed_on_restore(self):
        old=deepcopy(self.base);old['schemaVersion']=7;old['skills']=legacy_skills(old['skills']);old.pop('monsterDebuffs')
        old['skilledMonsters']=[{'id':'skilled_example'}]
        old['test']['skilledEnabled']=True;old['rules']['monsterCastSeconds']=.7
        snapshot=deepcopy(old)
        with self.assertRaises(ValueError): b.validate(old)
        restored=b.migrate_saved_rarities(old)
        self.assertEqual(old,snapshot);self.assertEqual(restored,{**self.base,"monsterDebuffs":{}})
        self.assertNotIn('resolvedSkilledMonsters',b.render(restored))
    def test_gold_migration_and_validation(self):
        old=deepcopy(self.base);old['schemaVersion']=8;old['skills']=legacy_skills(old['skills']);old.pop('monsterDebuffs');old['monsterLoot']={'monster_0001':[dict(self.row)]}
        amounts={}
        for row in old['monsters']:
            row['gold']=row['level']+20;amounts[row['id']]=row['gold']
        snapshot=deepcopy(old)
        new=b.migrate_saved_rarities(old)
        self.assertEqual(old,snapshot)
        for row in new['monsters']:
            self.assertNotIn('gold',row)
            self.assertEqual(new['monsterLoot'][row['id']][0],dict(itemId=61,min=amounts[row['id']],max=amounts[row['id']],chancePct=100))
        self.assertEqual(new['monsterLoot']['monster_0001'][1],self.row)
        self.assertEqual(b.migrate_saved_rarities(new),new)
        modified=deepcopy(new);modified['monsterLoot']['monster_0001'][0].update(min=2,max=6,chancePct=55)
        b.validate(modified)
        b.validate_new_loot_items(self.draft(),modified,self.deps['items'].snapshot())
        self.assertNotIn('gold',b.FIELDS['monsters'])
    def test_api_roundtrip_cas_and_invalid_item(self):
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'gameplay.json';out=Path(tmp)/'registry.luau'
            src.write_text(json.dumps(self.base),encoding='utf8');out.write_text(b.render(self.base),encoding='utf8')
            with patch.object(b,'SOURCE',src),patch.object(b,'OUTPUT',out):
                code,initial=api.read('/api/balance',self.deps);self.assertEqual(code,200)
                draft=self.draft();payload={'revision':initial['revision'],'balance':draft}
                status,saved=api.write('/api/balance',lambda:payload,self.deps);self.assertEqual(status,200,saved)
                self.assertEqual(saved['balance']['monsterLoot'],draft['monsterLoot'])
                self.assertEqual(out.read_text(encoding='utf8'),b.render(draft))
                self.assertEqual(api.write('/api/balance',lambda:payload,self.deps)[0],409)
                for bad_id in [3,4,5,999]:
                    bad=deepcopy(draft);bad['monsterLoot']['monster_0002']=[dict(self.row,itemId=bad_id)]
                    status,_=api.write('/api/balance',lambda:{'revision':saved['revision'],'balance':bad},self.deps)
                    self.assertEqual(status,400,bad_id);self.assertEqual(b.load(),draft)
                # Existing stale reference can be removed or left unchanged while editing other stats.
                self.deps['items'].rows[0]['retired']=True
                other=deepcopy(draft);other['monsters'][0]['hp']+=1
                status,edited=api.write('/api/balance',lambda:{'revision':saved['revision'],'balance':other},self.deps)
                self.assertEqual(status,200,edited)
                other['monsterLoot']={}
                self.assertEqual(api.write('/api/balance',lambda:{'revision':edited['revision'],'balance':other},self.deps)[0],200)
    def test_projection_stale_rejected_for_new_item(self):
        draft=self.draft()
        catalog=self.deps['items'].snapshot();catalog['options']['runtimeProjectionReady']=False
        previous=deepcopy(self.base);previous['monsterLoot']={}
        with self.assertRaisesRegex(ValueError,'projection is stale'):b.validate_new_loot_items(previous,draft,catalog)
    def test_retire_references_blocked_and_unrelated_allowed(self):
        data=self.draft();data['monsterLoot']['monster_0002']=[dict(self.row)]
        class DB:
            def __init__(self):self.sql=[]
            def __enter__(self):return self
            def __exit__(self,*args):return False
            def execute(self,sql,params=None):
                self.sql.append(sql)
                class Result:
                    def fetchone(self):return {'retired_at':None}
                return Result()
        db=DB();cat=EconomyCatalog(ROOT,SimpleNamespace(list=lambda:[]))
        cat.database=SimpleNamespace(connect=lambda:db);cat._state=lambda *_a,**_k:{'initialized':True,'revision':12}
        cat.export=lambda:None;cat.snapshot=lambda:{'options':{'runtimeProjectionReady':True}}
        with patch.object(b,'load',return_value=data):
            with self.assertRaisesRegex(ValueError,'Remove item from monster loot first: monster_0001, monster_0002'):
                cat.retire({'revision':12,'id':1})
            self.assertFalse(any('retired_at = now()' in sql for sql in db.sql))
            cat.retire({'revision':12,'id':2})
            self.assertTrue(any('retired_at = now()' in sql for sql in db.sql))
if __name__=='__main__':unittest.main()
