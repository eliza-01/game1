"""M803: real SQLite/manifest authoring, generated identity runtime data and UI."""
from pathlib import Path
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from copy import deepcopy

ROOT = Path(__file__).resolve().parents[2]
CC = ROOT / 'system/control-center'
sys.path.insert(0, str(CC))
from monster_store import MonsterStore
from monster_animation_store import MonsterAnimationStore
from monster_spawn_store import MonsterSpawnStore
import npc_definitions as definitions


class M803NpcDefinitions(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='m803-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.npcs = MonsterStore(self.root, kind='npc')
        with self.npcs.connect() as db:
            for slug in ('guard_02', 'guard_01'):
                db.execute('''INSERT INTO monsters(slug,name_en,model_source_path,model_sha256,model_asset_id,
                    model_published_sha256,created_at,updated_at,skeleton_signature) VALUES(?,?,?,?,?,?,?,?,?)''',
                    (slug, 'Guard', 'assets/source/npcs/'+slug+'/model/'+slug+'.fbx', 'sha', '12345', 'sha', 0, 0, 'rig'))
        self.npcs.export()
        self.anim = MonsterAnimationStore(self.root, kind='npc')
        self.store = self.new_store()

    def new_store(self):
        def bridge(action, **kw):
            if action == 'place':
                return {'mapKey': kw['map_key'], 'placeId': 17, 'position': {'x':4,'y':10,'z':6}, 'yawDegrees':45}
            return {'synchronized': True}
        return MonsterSpawnStore(self.root, self.npcs, self.anim, bridge, kind='npc')

    def definition(self, name='Marcus', title='North Gate', profile='city_guard', **kwargs):
        return self.store.save_npc_identity({'action':'definition','assetSlug':'guard_02', 'name':name,
            'title':title, 'profileId':profile, **kwargs})['item']

    def place(self, row):
        draft = self.store.place({'monsterSlug':row['assetSlug'],'npcDefinitionId':row['id']})['draft']
        return self.store.register(draft)['record']

    def runtime(self):
        return json.loads(self.store.registry_path.read_text().split('JSONDecode([==[',1)[1].split(']==])',1)[0])

    def test_identity_profiles_and_shared_assets(self):
        marcus=self.definition(stats={'MaxHP':1250},behavior={'retaliateWhenAttacked':False})
        edward=self.definition('Edward','South Gate')
        self.assertNotEqual(marcus['id'],edward['id'])
        a,b=self.place(marcus),self.place(edward)
        self.assertNotEqual(a['spawnId'],b['spawnId'])
        self.assertEqual(a['monsterSlug'],b['monsterSlug'])
        rows={r['npcDefinitionId']:r for r in self.store.snapshot()['records']}
        self.assertEqual(rows[marcus['id']]['monster']['name'],'Marcus')
        self.assertEqual(rows[edward['id']]['npcDefinition']['title'],'South Gate')
        self.assertEqual(rows[marcus['id']]['effectiveProfile']['stats']['MaxHP'],1250)
        self.assertEqual(rows[edward['id']]['effectiveProfile']['stats']['MaxHP'],1000)
        self.assertFalse(rows[marcus['id']]['effectiveProfile']['behavior']['retaliateWhenAttacked'])
        old_digest=self.runtime()['sourceDigest']
        profile=deepcopy(definitions.PRESETS['city_guard']);profile['stats']['MaxHP']=2000
        self.store.save_npc_identity({'action':'profile','id':'city_guard',**profile})
        rows={r['npcDefinitionId']:r for r in self.store.snapshot()['records']}
        self.assertEqual(rows[edward['id']]['effectiveProfile']['stats']['MaxHP'],2000)
        self.assertEqual(rows[marcus['id']]['effectiveProfile']['stats']['MaxHP'],1250)
        self.assertNotEqual(self.runtime()['sourceDigest'],old_digest)
        self.assertEqual(len(self.runtime()['definitions']),2)
        self.assertEqual(len(self.npcs.list()),2)
        self.assertTrue(self.store.validate()['ok'])
        for action,key in [('delete-profile','city_guard'),('delete-definition',marcus['id'])]:
            with self.assertRaises(ValueError):self.store.save_npc_identity({'action':action,'id':key})
        with self.assertRaises(ValueError):self.store.place({'monsterSlug':'guard_01','npcDefinitionId':marcus['id']})
        with self.assertRaises(ValueError):self.store.save_npc_identity({'action':'definition',**marcus,'assetSlug':'guard_01'})
        self.assertIn(a['spawnId'],self.store.monster_usage('guard_02'))
        unplaced=self.definition('Unplaced')
        self.assertIn(unplaced['id'],self.store.monster_usage('guard_02'))

    def test_migration_preserves_spawn_and_asset_defaults(self):
        legacy=self.store._empty()
        for i,slug in enumerate(('guard_01','guard_02','guard_02')):
            key='spawn-'+str(i)*32
            legacy['records'][key]={'spawnId':key,'monsterSlug':slug,'mapKey':'main','placeId':17,
                'position':{'x':i,'y':5,'z':2},'yawDegrees':45,'respawnSeconds':10,'enabled':True,'homeRadiusStuds':16}
        original=json.dumps(legacy).encode();self.store.manifest_path.write_bytes(original)
        self.store=self.new_store();first=self.store._load()
        self.assertEqual(self.store.manifest_path.with_suffix('.m803.backup.json').read_bytes(),original)
        self.assertEqual(len(first['npcDefinitions']),3)
        for key,row in first['records'].items():
            self.assertEqual({k:v for k,v in row.items() if k!='npcDefinitionId'},legacy['records'][key])
            d=first['npcDefinitions'][row['npcDefinitionId']]
            self.assertEqual(d['profileId'],'asset_default');self.assertEqual(d['name'],'');self.assertEqual(d['stats'],{})
        self.store=self.new_store();self.assertEqual(self.store._load(),first)
        self.assertEqual(len(self.runtime()['records']),3)

    def test_validation_and_long_string_safety(self):
        for fields in ({'stats':{'MaxHP':0}},{'stats':{'MaxHP':float('nan')}},{'behavior':{'retaliateWhenAttacked':1}},{'stats':{'unknown':1}}):
            before=self.store.manifest_path.read_bytes()
            with self.assertRaises(ValueError):self.definition(**fields)
            self.assertEqual(self.store.manifest_path.read_bytes(),before)
        row=self.definition('Name ]==] Маркус')
        self.assertEqual(self.runtime()['definitions'][row['id']]['name'],row['name'])

    def test_semantic_slots_and_persistent_warning(self):
        folder=self.root/'inbox';folder.mkdir()
        (folder/'guard_02_base_dialog.rbxm').write_bytes(b'dialog')
        (folder/'guard_02_1hs_attack_01.rbxm').write_bytes(b'attack')
        (folder/'talking_custom.rbxm').write_bytes(b'custom')
        scan=self.anim.scan_folder('guard_02',str(folder))
        self.assertEqual(scan['recognized'],2);self.assertEqual(len(scan['unassigned']),1)
        self.anim.assign_file('guard_02',str(folder/'talking_custom.rbxm'),'idle_special',1,'base')
        row=next(r for r in self.anim.list_for_monster('guard_02') if r['slot']=='idle_special')
        self.assertIn('Non-standard',row['namingWarning'])
        with self.npcs.connect() as db:
            db.execute("UPDATE monster_animation_clips SET asset_id='98765',published_sha256=sha256 WHERE id=?",(row['clip_id'],))
        self.anim=MonsterAnimationStore(self.root,kind='npc')
        self.assertEqual(self.anim.scan_folder('guard_02',str(folder))['unchanged'],3)
        row=next(r for r in self.anim.list_for_monster('guard_02') if r['slot']=='idle_special')
        self.assertTrue(row['namingWarning']);self.assertEqual(row['asset_id'],'98765')
        self.anim.rename_npc_binding(row['binding_id'],'base','guard_02_base_idle_special_01.rbxm')
        row2=next(r for r in self.anim.list_for_monster('guard_02') if r['slot']=='idle_special')
        self.assertFalse(row2['namingWarning']);self.assertEqual(row2['clip_id'],row['clip_id']);self.assertEqual(row2['asset_id'],'98765')
        self.assertTrue((folder/'guard_02_base_idle_special_01.rbxm').exists())
        self.assertEqual(self.anim.scan_folder('guard_02',str(folder))['unchanged'],3)
        dialog=next(r for r in self.anim.list_for_monster('guard_02') if r['slot']=='dialog')
        self.assertTrue(dialog['runtimePending'])
        self.assertEqual(set(self.store.readiness('guard_02')['animationCoverage']),{'idle','idle_special','walk','run','combat_idle','attack','death','dialog'})

    def test_actual_spawn_profile_resolver(self):
        lua=shutil.which('lua') or shutil.which('texlua')
        if not lua:self.skipTest('Lua interpreter unavailable')
        source=(ROOT/'src/server/npc/NpcSpawnerService.luau').read_text()
        helper=source.split('local function resolveIdentity(',1)[1].split('local function spawnOne',1)[0]
        code='''table.clone=function(t) local r={} for k,v in pairs(t) do r[k]=v end return r end
local NpcSpawnRegistry={definitions={npc_one={id="npc_one",assetSlug="guard_02",profileId="city_guard",stats={MaxHP=1250},behavior={retaliateWhenAttacked=false}},npc_two={id="npc_two",assetSlug="guard_02",profileId="asset_default",stats={},behavior={}}},profiles={city_guard={stats={MaxHP=1000,Damage=30},behavior={retaliateWhenAttacked=true}}}}
local function resolveIdentity('''+helper+'''
local asset={stats={MaxHP=100,Damage=10},behavior={retaliateWhenAttacked=true}}
local identity,stats,behavior=resolveIdentity({npcDefinitionId="npc_one",monsterSlug="guard_02"},asset)
assert(identity.id=="npc_one" and stats.MaxHP==1250 and stats.Damage==30 and behavior.retaliateWhenAttacked==false)
local identity2,stats2,behavior2=resolveIdentity({npcDefinitionId="npc_two",monsterSlug="guard_02"},asset)
assert(identity2.id=="npc_two" and stats2.MaxHP==100 and behavior2.retaliateWhenAttacked==true)
assert(asset.stats.MaxHP==100 and NpcSpawnRegistry.profiles.city_guard.stats.MaxHP==1000 and NpcSpawnRegistry.profiles.city_guard.behavior.retaliateWhenAttacked==true)
assert(resolveIdentity({npcDefinitionId="npc_one",monsterSlug="guard_01"},asset)==nil)
assert(resolveIdentity({npcDefinitionId="absent",monsterSlug="guard_02"},asset)==nil)
'''
        path=self.root/'resolver.lua';path.write_text(code)
        result=subprocess.run([lua,str(path)],capture_output=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_browser_creation_and_placement(self):
        try:from playwright.sync_api import sync_playwright
        except ImportError:self.skipTest('Playwright unavailable')
        binary=shutil.which('chromium') or shutil.which('chromium-browser')
        if not binary:self.skipTest('Chromium unavailable')
        html=(CC/'static/index.html').read_text()
        panel=html[html.index('<div class="panel hero npc-spawn-hero">'):html.index('<div id="kanban-view" hidden>')]
        def api(path,opts):
            body=json.loads((opts or {}).get('body') or '{}')
            if path=='/api/npc-spawns':return self.store.snapshot()
            if path.endswith('/identity'):return self.store.save_npc_identity(body)
            if path.endswith('/place'):return self.store.place(body)
            if path.endswith('/register'):return self.store.register(body)
            raise AssertionError(path)
        with sync_playwright() as pw:
            browser=pw.chromium.launch(executable_path=binary,headless=True,args=['--no-sandbox'])
            try:
                page=browser.new_page();page.set_content(panel)
                page.expose_function('callApi',api)
                page.evaluate('''() => {window.$=id=>document.getElementById(id);window.esc=v=>String(v??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;');window.request=(p,o)=>callApi(p,o||{});window.toast=()=>{};window.confirm=()=>true;window.prompt=()=>"Custom";}''')
                for name in ('npc-identities.js','npc-spawns.js'):page.add_script_tag(path=str(CC/'static'/name))
                page.wait_for_function("document.querySelector('#npc-spawn-npc').options.length===2")
                page.select_option('#npc-spawn-npc','guard_02');page.fill('#npc-identity-name','Marcus');page.fill('#npc-identity-title','North Gate')
                page.select_option('#npc-identity-profile','city_guard');page.locator('#npc-identity-overrides summary').click()
                page.fill('#npc-identity-field-MaxHP','1250');page.click('#npc-identity-save')
                page.wait_for_function("document.querySelector('#npc-identity-select').value.startsWith('npc_') && !document.querySelector('#npc-spawn-place').disabled")
                first=page.input_value('#npc-identity-select');page.click('#npc-spawn-place')
                page.wait_for_function("!document.querySelector('#npc-spawn-register').disabled")
                page.click('#npc-spawn-register');page.wait_for_function("document.querySelector('#npc-spawn-count').textContent==='1' && !document.querySelector('#npc-identity-new').disabled")
                page.click('#npc-identity-new');page.fill('#npc-identity-name','Edward');page.select_option('#npc-identity-profile','city_guard');page.click('#npc-identity-save')
                page.wait_for_function(f"document.querySelector('#npc-identity-select').value.startsWith('npc_') && document.querySelector('#npc-identity-select').value!=='{first}' && !document.querySelector('#npc-identity-select').disabled")
                page.select_option('#npc-identity-select',first)
                self.assertEqual(page.input_value('#npc-identity-name'),'Marcus');self.assertEqual(page.input_value('#npc-identity-field-MaxHP'),'1250')
                self.assertEqual(len(self.store.snapshot()['npcDefinitions']),2)
            finally:browser.close()

if __name__=='__main__':unittest.main()
