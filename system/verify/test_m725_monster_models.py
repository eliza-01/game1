"""M725: independent balance/visual identity, fallback, migration and view order."""
from copy import deepcopy
import json
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance, monster_models, actor_range_migration
from api import balance as api
from monster_spawn_store import MonsterSpawnStore, REQUIRED_ANIMATION_SLOTS
from sqlite_connection import connect as connect_sqlite

class Models:
    def __init__(self, *slugs):
        self.rows={s:dict(slug=s,name_en=s.title(),status='PUBLISHED',model_asset_id='123') for s in slugs}
    def get(self, slug): return self.rows.get(slug)
    def list(self): return list(self.rows.values())
    def snapshot(self): return {'items':self.list()}
class Clips:
    def list_for_monster(self, slug): return [{'slot':s,'status':'PUBLISHED'} for s in (*REQUIRED_ANIMATION_SLOTS,'idle')]

class MonsterModelsM725(unittest.TestCase):
    def setUp(self):
        self.data=game_balance.load()
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.source=self.root/'config/balance/gameplay.json';self.source.parent.mkdir(parents=True)
        self.source.write_text(json.dumps(self.data), encoding="utf-8")
        self.output=self.root/"src/shared/balance/BalanceRegistry.luau";self.output.parent.mkdir(parents=True);self.output.write_text(game_balance.render(self.data), encoding="utf-8")
        self.models=Models('gremlin');self.npcs=Models('guard_01')
        self.monster=MonsterSpawnStore(self.root,self.models,Clips(),None)
        self.npc=MonsterSpawnStore(self.root,self.npcs,Clips(),None,kind='npc')
        self.monster.visual_stores={'monster':self.monster,'npc':self.npc}
    def resolver(self):return monster_models.Resolver(self.data,self.monster.visual_stores)
    def test_direct_and_stub_resolution(self):
        toad=self.data['monsters'][0];gremlin=self.data['monsters'][10]
        self.assertEqual(monster_models.primary(self.data,'gremlin')['id'],'monster_0011')
        result=self.resolver().resolve(toad);self.assertEqual((result[0]['slug'],result[1],result[2],result[3]['ready']),('gremlin','monster',True,True))
        self.assertFalse(self.resolver().resolve(gremlin)[2])
        self.data['monsterStub']='npc:guard_01'
        self.assertEqual(self.resolver().resolve(toad)[1:3],('npc',True))
        self.models.rows['toad']=dict(slug='toad',name_en='Toad',status='PUBLISHED',model_asset_id='456')
        self.assertFalse(self.resolver().resolve(toad)[2])
        self.models.rows['toad']['status']='LOCAL_ONLY';self.assertTrue(self.resolver().resolve(toad)[2])
        del self.models.rows['toad'];self.data['monsterStub']='npc:missing'
        self.assertFalse(self.resolver().resolve(toad)[3]['ready'])
        self.assertEqual(toad,self.data['monsters'][0])
    def test_saved_zone_and_api(self):
        row=self.data['monsters'][0]
        saved=self.monster.studio_apply({'action':'apply','spawnId':'spawn-123456789abc','balanceId':row['id'],'placeId':42,'position':{'x':1,'y':2,'z':3}})['record']
        self.assertTrue(saved['stub']);self.assertTrue(saved['readiness']['ready']);self.assertEqual(saved['monsterName'],row['nameEn'])
        out=self.output
        deps={'weapons':Models(),'monsters':self.models,'npcs':self.npcs,'monster_spawns':self.monster,'npc_spawns':self.npc}
        with patch.object(game_balance,'SOURCE',self.source),patch.object(game_balance,'OUTPUT',out):
            draft=deepcopy(self.data);draft['weaponBindings']={};draft['monsterStub']='npc:guard_01'
            code,result=api.write('/api/balance',lambda:{'balance':draft,'revision':game_balance.digest(self.data)},deps)
            self.assertEqual(code,200,result)
            self.assertEqual(game_balance.load()['monsterStub'],'npc:guard_01')
            self.assertEqual(self.monster.studio_catalog()['records'][0]['modelKind'],'npc')
            draft['monsterStub']='npc:missing'
            self.assertEqual(api.write('/api/balance',lambda:{'balance':draft,'revision':result['revision']},deps)[0],400)
    def test_migration_only_once(self):
        class Store:
            def __init__(self,p):self.path=p;self.exports=0
            def connect(self):return connect_sqlite(self.path)
            def export(self):self.exports+=1
        store=Store(self.root/'migration.db')
        with store.connect() as c:
            c.execute('CREATE TABLE monster_behavior (attack_radius_studs REAL)')
            c.executemany('INSERT INTO monster_behavior VALUES (?)',[(5,),(7,),(8,),(9,),(10,),(16,)])
        actor_range_migration.apply(store)
        with store.connect() as c:
            self.assertEqual([r[0] for r in c.execute('SELECT attack_radius_studs FROM monster_behavior')],[10,10,10,9,10,16]);c.execute('UPDATE monster_behavior SET attack_radius_studs=6 WHERE rowid=1')
        actor_range_migration.apply(store)
        with store.connect() as c:self.assertEqual(c.execute('SELECT attack_radius_studs FROM monster_behavior WHERE rowid=1').fetchone()[0],6)
        self.assertEqual(store.exports,1)
        # Context exit must release the DB handle even while c is still referenced.
        with self.assertRaises(sqlite3.ProgrammingError):
            c.execute("SELECT 1")
        store.path.unlink()
    @unittest.skipUnless(shutil.which('node'),'Node not installed')
    def test_registry_sort_search(self):
        script='''const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');const ctx={window:{}};vm.runInNewContext(fs.readFileSync(process.argv[1],'utf8'),ctx);const v=ctx.window.game1MonsterRegistryView;const source=v.entries([{slug:'a',name_en:'A',bone_count:20},{slug:'b',name_en:'B',bone_count:9}],[]);const ids=x=>Array.from(x,r=>r.row.slug);assert.deepEqual(ids(v.rows(source,'','skeleton')),['b','a']);assert.deepEqual(ids(v.rows(source,'','skeleton',true)),['a','b']);assert.deepEqual(ids(v.rows(source,'B','name')),['b']);assert.deepEqual(ids(source),['a','b']);'''
        subprocess.run(['node','-e',script,str(ROOT/'system/control-center/static/monster-registry-view.js')],check=True,capture_output=True,text=True)
    @unittest.skipUnless(shutil.which('texlua'),'Lua interpreter not installed')
    def test_runtime_resolver(self):
        subprocess.run(['texlua',str(ROOT/'system/verify/monster_visual_m725.lua'),str(ROOT)],check=True,capture_output=True,text=True)
