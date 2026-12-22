"""Monster attack delay: canonical edit, validation, CAS, and export."""
from copy import deepcopy
from skill_legacy_fixture import legacy_skills
import json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b, skill_balance as skills
from api import balance as api
class FakeStore:
    def __init__(self, rows): self.rows=rows
    def snapshot(self): return {'items':self.rows}
class MonsterAttackDelay(unittest.TestCase):
    def setUp(self):
        self.data=b.load()
        self.assertEqual(len(self.data['monsters']),70)
    def test_defaults_projection(self):
        self.assertTrue(all(type(r['attackDelayMs']) is int and 0<=r['attackDelayMs']<=5000 for r in self.data['monsters']))
        self.assertEqual(b.OUTPUT.read_text(encoding='utf8'),b.render(self.data))
    def test_validation(self):
        for v in [-1,5001,0.5,'300',True,float('nan')]:
            draft=deepcopy(self.data);draft['monsters'][0]['attackDelayMs']=v
            with self.assertRaises(ValueError): b.validate(draft)
        for v in [0,1,300,5000]:
            draft=deepcopy(self.data);draft['monsters'][0]['attackDelayMs']=v
            b.validate(draft)
    def test_editor_api_roundtrip_and_conflict(self):
        deps={'weapons':FakeStore([]),'monsters':FakeStore([])}
        base=deepcopy(self.data);base['weaponBindings']={};base['monsterModels']={}
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'gameplay.json';out=Path(tmp)/'registry.luau'
            src.write_text(json.dumps(base),encoding='utf8');out.write_text(b.render(base),encoding='utf8')
            with patch.object(b,'SOURCE',src),patch.object(b,'OUTPUT',out):
                code,initial=api.read('/api/balance',deps);self.assertEqual(code,200)
                draft=deepcopy(initial['balance']);previous=draft['monsters'][1]['attackDelayMs']
                draft['monsters'][0]['attackDelayMs']=725
                req={'balance':draft,'revision':initial['revision']}
                code,result=api.write('/api/balance',lambda:req,deps);self.assertEqual(code,200,result)
                code,reopened=api.read('/api/balance',deps);self.assertEqual(code,200)
                self.assertEqual(reopened['balance']['monsters'][0]['attackDelayMs'],725)
                self.assertEqual(reopened['balance']['monsters'][1]['attackDelayMs'],previous)
                self.assertEqual(out.read_text(encoding='utf8'),b.render(draft))
                self.assertEqual(api.write('/api/balance',lambda:req,deps)[0],409)
                invalid=deepcopy(draft);invalid['monsters'][0]['attackDelayMs']=5001
                self.assertEqual(api.write('/api/balance',lambda:{'balance':invalid,'revision':result['revision']},deps)[0],400)
                self.assertEqual(b.load(),draft)
    def test_legacy_recovery_is_explicit_and_stat_preserving(self):
        old=deepcopy(self.data);old['schemaVersion']=6;old['skills']=legacy_skills(old['skills']);old.pop('monsterLoot');old.pop('monsterDebuffs')
        for row in old['monsters']: row.pop('attackDelayMs')
        saved=deepcopy(old)
        with self.assertRaises(ValueError): b.validate(old)
        prepared=b.migrate_saved_rarities(old)
        self.assertEqual(old,saved)
        self.assertTrue(all(r['attackDelayMs']==300 for r in prepared['monsters']))
        self.assertEqual([{k:v for k,v in r.items() if k!='attackDelayMs'} for r in prepared['monsters']],old['monsters'])
        self.assertEqual({k:v for k,v in prepared.items() if k not in ('monsters','schemaVersion','monsterLoot','monsterDebuffs','skills')},{k:v for k,v in old.items() if k not in ('monsters','schemaVersion','monsterLoot','monsterDebuffs','skills')})
        self.assertEqual(prepared['schemaVersion'],11);self.assertEqual(prepared['monsterLoot'],{})
        self.assertEqual(b.migrate_saved_rarities(prepared),prepared)
        b.validate(prepared);self.assertIn('[\"attackDelayMs\"] = 300',b.render(prepared))
        prepared['monsters'][0]['attackDelayMs']=725
        self.assertEqual(b.migrate_saved_rarities(prepared)['monsters'][0]['attackDelayMs'],725)
        # Recovered snapshots get a fresh registry, never the older mismatched projection.
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'gameplay.json';out=Path(tmp)/'BalanceRegistry.luau'
            src.write_text(json.dumps(prepared),encoding='utf8');out.write_text(b.render(prepared),encoding='utf8')
            self.assertEqual(json.loads(src.read_text(encoding='utf8')),prepared)
            with patch.object(b,'SOURCE',src),patch.object(b,'OUTPUT',out): self.assertEqual(b.load(),prepared)
    def test_legacy_rarity_and_delay_migrate_together(self):
        old=deepcopy(self.data);old['schemaVersion']=6;old['skills']=legacy_skills(old['skills']);old.pop('monsterLoot');old.pop('monsterDebuffs')
        for row in old['monsters']: row.pop('attackDelayMs')
        offsets=old['monsterRarityOffsets'];offsets['hard']=offsets.pop('uncommon')
        old['weapons'][0]['rarity']='mythical'
        prepared=b.migrate_saved_rarities(old)
        self.assertEqual(prepared['weapons'][0]['rarity'],'mystic')
        self.assertEqual(prepared['monsterRarityOffsets']['uncommon'],offsets['hard'])
        self.assertTrue(all(row['attackDelayMs']==300 for row in prepared['monsters']))
        b.validate(prepared)
    def test_browser_control_contract(self):
        js=(ROOT/'system/control-center/static/game-balance.js').read_text(encoding='utf8')
        self.assertIn("'attackRange','attackSpeed','attackDelayMs','runSpeed'",js)
        self.assertIn("attackDelayMs:'Attack Delay · ms'",js)
        self.assertIn("input.min='0';input.max='5000';input.step='1'",js)
        self.assertIn('limited to 50% of the attack cycle',js)
        self.assertIn('values below 25 use 25 in combat',js)
if __name__=='__main__':unittest.main()
