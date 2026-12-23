"""Append-only authored monster profiles, real API save/CAS and preserved references."""
from copy import deepcopy
from pathlib import Path
import json
import tempfile
import unittest
from unittest.mock import patch
from test_monster_loot_data import Store, b, api

class ProfileCreation(unittest.TestCase):
    def test_create_and_duplicate(self):
        base=b.load();base['weaponBindings']={};base['monsterModels']={}
        models=Store([{'slug':'fixture','name_en':'Fixture','status':'PUBLISHED'}])
        deps={'weapons':Store([]),'monsters':models,'items':Store([{'id':61,'slug':'gold','kind':'currency','subtype':'stack'},{'id':1,'slug':'wood','kind':'material','subtype':'raw'}])}
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp);source=path/'gameplay.json';output=path/'registry.luau'
            source.write_text(json.dumps(base),encoding='utf8');output.write_text(b.render(base),encoding='utf8')
            with patch.object(b,'SOURCE',source),patch.object(b,'OUTPUT',output):
                draft=deepcopy(base)
                src=draft['monsters'][0];identity=f'monster_{len(base["monsters"])+1:04d}'
                new={**src,'id':identity,'nameEn':'Fixture','nameRu':'Fixture','level':2,'damage':src['damage']+1}
                draft['monsters'].append(new);draft['monsterModels'][identity]='fixture'
                draft['monsterLoot'][identity]=[{'itemId':61,'min':2,'max':2,'chancePct':100}]
                draft['monsterDebuffs'][identity]=[{'skillId':'skill_poison','castMs':2000,'useChancePct':50,'applyChancePct':100}]
                payload={'balance':draft,'revision':b.digest(base)}
                status,result=api.write('/api/balance',lambda:payload,deps);self.assertEqual(status,200,result)
                saved=b.load();self.assertEqual(saved,draft)
                self.assertEqual(saved['monsters'][:-1],base['monsters'])
                self.assertIn(identity,b.OUTPUT.read_text(encoding='utf8'))
                self.assertEqual(api.write('/api/balance',lambda:payload,deps)[0],409)
                remove=deepcopy(saved);remove['monsters'].pop()
                for key in ('monsterModels','monsterLoot','monsterDebuffs'):remove[key].pop(identity)
                self.assertEqual(api.write('/api/balance',lambda:{'balance':remove,'revision':result['revision']},deps)[0],400)
                self.assertEqual(b.load(),saved)
                for bad in ({'id':'monster_9999'},{'type':'bad'},{'level':36}):
                    invalid=deepcopy(saved);invalid['monsters'][-1].update(bad)
                    with self.assertRaises(ValueError):b.validate(invalid)
                self.assertEqual(b.load(),saved)

if __name__=='__main__':unittest.main()
