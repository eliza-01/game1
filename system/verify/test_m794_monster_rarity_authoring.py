"""M794 fixed rarity authoring: real store, generated registry, Lua and browser doubles."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import test_m560_studio_monster_spawns as fixtures
import test_m733_database_columns as browser_fixture
from test_m793_monster_rarity_runtime import adapt_initial
from services import game_balance, monster_rarity_balance, monster_evolution

ROOT = Path(__file__).resolve().parents[2]
VERIFY = ROOT / 'system/verify'
FORM = ROOT / 'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau'
TIERS = monster_rarity_balance.PROFILES


def update(record, **changes):
    return {'spawnId': record['spawnId'], 'expectedUpdatedAtUtc': record['updatedAtUtc'], 'changes': changes}


def registry(store):
    return json.loads(store.registry_path.read_text(encoding='utf8').split('JSONDecode([==[', 1)[1].split(']==])', 1)[0])


def as_lua(value):
    if isinstance(value, dict): return '{' + ','.join('[' + as_lua(k) + ']=' + as_lua(v) for k,v in value.items()) + '}'
    if isinstance(value, list): return '{' + ','.join(map(as_lua,value)) + '}'
    if isinstance(value, str): return json.dumps(value, ensure_ascii=False)
    if isinstance(value, bool): return 'true' if value else 'false'
    if value is None: return 'nil'
    return str(value)


class RarityAuthoring(unittest.TestCase):
    setUp = fixtures.StudioSpawnTests.setUp

    def test_six_tiers_without_tint_and_batch_round_trip(self):
        source = self.source.read_bytes()
        # Tint may be unavailable, stale or OFF. Authoring must not even consult it.
        with patch.object(monster_evolution, 'read_runtime', side_effect=AssertionError('Tint is not a gameplay dependency')):
            catalog = self.store.studio_catalog()
            self.assertEqual(catalog['monsterRarityLimits'], monster_rarity_balance.limits())
            self.assertEqual(catalog['monsterRarityOffsets'], self.data['monsterRarityOffsets'])
            self.assertNotIn('tintProfiles', catalog)
            saved = [self.store.studio_apply({**self.payload,'spawnId':f'spawn-m794-{i:012d}','rarity':tier})['record'] for i,tier in enumerate(TIERS)]
            self.assertEqual([r['rarity'] for r in saved], list(TIERS))
            changes = [update(r, rarity=tier) for r,tier in zip(saved,reversed(TIERS))]
            changed = self.store.database_update({'updates':changes})['records']
            self.assertEqual([r['rarity'] for r in changed], list(reversed(TIERS)))
            by_id = {r['spawnId']: r for r in self.store.studio_catalog()['records']}
            exported = {r['spawnId']:r for r in registry(self.store)['records']}
            for old, new in zip(saved, changed):
                self.assertEqual(by_id[old['spawnId']], new)
                self.assertEqual(new['position'], old['position'])
                self.assertEqual(new['balanceId'], old['balanceId'])
                self.assertEqual(exported[old['spawnId']].get('rarity','origin'),new['rarity'])
                self.assertEqual(self.store._fingerprint(old), self.store._fingerprint(new))
            self.assertEqual(self.source.read_bytes(), source)

    def test_old_zones_default_and_rarity_persists_on_base_change(self):
        old = self.store.studio_apply(self.payload)['record']
        self.assertNotIn('rarity', old)
        self.assertNotIn('rarity', registry(self.store)['records'][0])
        # Old plugin requests omit rarity, and must not overwrite an existing tier.
        rare = self.store.database_update({'updates':[update(old, rarity='rare')]})['records'][0]
        new_id = next(r['id'] for r in self.data['monsters'] if r['id'] != rare['balanceId'])
        changed = self.store.database_update({'updates':[update(rare, balanceId=new_id)]})['records'][0]
        self.assertEqual(changed['rarity'], 'rare')
        studio = self.store.studio_apply({**self.payload,'expectedUpdatedAtUtc':changed['updatedAtUtc']})['record']
        self.assertEqual(studio['rarity'], 'rare')
        self.assertEqual(studio['balanceId'],self.payload['balanceId'])
        origin = self.store.studio_apply({**self.payload,'expectedUpdatedAtUtc':studio['updatedAtUtc'],'rarity':'origin'})['record']
        self.assertEqual(origin['rarity'],'origin')
        self.assertNotIn('rarity', registry(self.store)['records'][0])

    def test_invalid_stale_and_unbound_legacy_rollback(self):
        a = self.store.studio_apply(self.payload)['record']
        b = self.store.studio_apply({**self.payload,'spawnId':'spawn-987654321abc'})['record']
        self.models.rows['unbound'] = {'slug':'unbound','name_en':'Unbound','status':'PUBLISHED','model_asset_id':'456'}
        legacy = self.store._validate({**self.payload,'spawnId':'spawn-123456789xyz','balanceId':None,'monsterSlug':'unbound'})
        manifest = self.store._load(); manifest['records'][legacy['spawnId']]=legacy; self.store._commit(manifest)
        before = self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()
        for invalid in ('random','adaptive','unknown','Rare',None,False,[],{}):
            with self.subTest(invalid=invalid), self.assertRaisesRegex(ValueError,'Invalid monster rarity'):
                self.store.database_update({'updates':[update(a, rarity='hero'),update(b, rarity=invalid)]})
            self.assertEqual(before,(self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()))
        for payload in ({**self.payload,'expectedUpdatedAtUtc':a['updatedAtUtc'],'rarity':'adaptive'}, {**self.payload,'expectedUpdatedAtUtc':'stale','rarity':'rare'}):
            with self.assertRaises(ValueError): self.store.studio_apply(payload)
        with self.assertRaisesRegex(ValueError,'requires a Database balance row'):
            self.store.database_update({'updates':[update(a, rarity='hero'),update(legacy,rarity='rare')]})
        self.assertEqual(before,(self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()))
        converted = self.store.database_update({'updates':[update(legacy,balanceId=self.toad['id'],rarity='hero')]})['records'][0]
        self.assertEqual(converted['rarity'],'hero')

    def test_saved_zone_registry_drives_actual_initialization(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable; run Studio fixture')
        for i, tier in enumerate(TIERS):
            self.store.studio_apply({**self.payload,'spawnId':f'spawn-m794-{i:012d}','rarity':tier})
        # Author with changed offset, then use generated BalanceRegistry and spawn projection.
        self.data['monsterRarityOffsets'] = dict(zip(TIERS,(0,8,18,28,38,48)))
        self.source.write_text(json.dumps(self.data),encoding='utf8')
        balance = self.root/'src/shared/balance/BalanceRegistry.luau'
        balance.write_text(game_balance.render(self.data),encoding='utf8')
        self.assertEqual(self.store.studio_catalog()['monsterRarityOffsets']['uncommon'],8)
        resolver = (ROOT/'src/shared/balance/MonsterRarityBalance.luau').read_text(encoding='utf8').replace('base: any, tier: any, baseAt: (number, string) -> any?, offsets: any, curve: any): any','base, tier, baseAt, offsets, curve)')
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            initial = d/'initial.lua'; initial.write_text(adapt_initial((ROOT/'src/server/monster/MonsterInitialAttributes.luau').read_text(encoding='utf8')),encoding='utf8')
            rarity = d/'rarity.lua'; rarity.write_text(resolver,encoding='utf8')
            zones = d/'zones.lua'; zones.write_text('return '+as_lua(registry(self.store)),encoding='utf8')
            result = subprocess.run([lua,str(VERIFY/'monster_rarity_runtime_m793.lua'),str(initial),str(balance),str(rarity),str(VERIFY/'studio_m794_monster_rarity_zones.luau'),str(zones)],capture_output=True,text=True,timeout=15)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
            self.assertIn('6 bound zone projections; 5 boosted; 0 unbound Origin zones',result.stdout)

    def test_actual_studio_rarity_picker(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable; run native picker')
        source = FORM.read_text(encoding='utf8')
        field = 'local function rarityField()'+source.split('local function rarityField()',1)[1].split('local function cancelDraft()',1)[0]
        field = field.replace('order += 1','order = order + 1').replace('(if fieldDraft.rarity == tier then "● " else "○ ")','(fieldDraft.rarity == tier and "● " or "○ ")')
        doubles = '''
local draft, selected = {rarity="origin"}, {level=35}
local catalog = {monsterRarityLimits={tiers={"origin","uncommon","rare","mystic","immortal","hero"}},monsterRarityOffsets={origin=0,uncommon=8,rare=18,mystic=28,immortal=38,hero=48}}
local content, order, busy, running = {}, 0, false, false
local Instance={new=function() return {} end}
local UDim2={new=function(...) return {...} end}
local runService={IsRunning=function() return running end}
local controls={}
local function line(parent,class,text,height)
    local item={Text=text,Parent=parent,Activated={Connect=function(self,fn) self.fire=fn end}}
    table.insert(controls,item); return item
end
local function label(text,height) return line(content,"TextLabel",text,height) end
'''
        assertions = '''
rarityField()
assert(#controls==7 and controls[1].Text:find("Effective Lv.35",1,true))
assert(controls[2].Text=="● Origin")
controls[3].Activated.fire(); assert(draft.rarity=="uncommon" and controls[1].Text:find("Effective Lv.43",1,true))
controls[7].Activated.fire(); assert(draft.rarity=="hero" and controls[1].Text:find("Effective Lv.83",1,true))
assert(controls[7].Text=="● Hero" and controls[3].Text=="○ Uncommon")
busy=true; controls[2].Activated.fire(); assert(draft.rarity=="hero"); busy=false
running=true; controls[2].Activated.fire(); assert(draft.rarity=="hero"); running=false
controls[2].Parent=nil; controls[2].Activated.fire(); assert(draft.rarity=="hero")
draft={rarity="rare"}; controls[7].Activated.fire(); assert(draft.rarity=="rare")
'''
        with tempfile.TemporaryDirectory() as d:
            file=Path(d)/'picker.lua';file.write_text(doubles+field+assertions,encoding='utf8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=15)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertIn('draft.rarity = if existing then (existing.rarity or "origin") else "origin"',source)
        self.assertIn('rarityField()\n        if placement then',source)


@unittest.skipUnless(browser_fixture.sync_playwright and shutil.which('chromium'),'Optional real-browser regression requires Playwright and Chromium')
class RarityBrowser(unittest.TestCase):
    def setUp(self):
        fixtures.StudioSpawnTests.setUp(self)
        browser_fixture.DatabaseColumnsM733.setUp(self)
    tearDown = browser_fixture.DatabaseColumnsM733.tearDown
    load = browser_fixture.DatabaseColumnsM733.load

    def test_real_browser_batch_saved_by_real_store(self):
        a=self.store.studio_apply({**self.payload,'rarity':'rare'})['record']
        b=self.store.studio_apply({**self.payload,'spawnId':'spawn-987654321abc'})['record']
        self.models.rows['unbound']={'slug':'unbound','name_en':'Unbound','status':'PUBLISHED','model_asset_id':'456'}
        legacy=self.store._validate({**self.payload,'spawnId':'spawn-123456789xyz','balanceId':None,'monsterSlug':'unbound'})
        manifest=self.store._load(); manifest['records'][legacy['spawnId']]=legacy; self.store._commit(manifest)
        self.data['monsterRarityOffsets']=dict(zip(TIERS,(0,8,18,28,38,48)))
        self.source.write_text(json.dumps(self.data),encoding='utf8')
        (self.root/'src/shared/balance/BalanceRegistry.luau').write_text(game_balance.render(self.data),encoding='utf8')
        ids=['balance-tabs','balance-content','balance-save','balance-status','balance-reload','balance-movement-disclosure','database-view','balance-panel','database-history-panel','balance-logs-panel','nav-balance','nav-asset-audit','nav-balance-logs','balance-logs-refresh']
        p=self.page
        p.set_content(''.join(f'<button id="{i}"></button>' if i in ['balance-save','balance-reload'] else f'<div id="{i}"></div>' for i in ids)+'<input id="balance-search">')
        def request(url, opt):
            if url=='/api/balance': return {'balance':self.data,'revision':'test','monsterModels':[],'stubModels':[],'weaponModels':[],'monsterRarityLimits':monster_rarity_balance.limits()}
            if url=='/api/monster-spawns/catalog': return self.store.studio_catalog()
            if url=='/api/monster-spawns/database-update': return self.store.database_update(json.loads(opt['body']))
            raise ValueError(url)
        p.expose_function('requestFromTest',request)
        p.evaluate('''()=>{window.$=id=>document.getElementById(id);window.game1RenderCharacterStartup=()=>{};window.request=(url,opt)=>requestFromTest(url,opt||null)}''')
        for name in ['database-table.js','monster-model-editor.js','skill-editor.js','game-balance.js']:self.load(name)
        p.evaluate('game1BalanceOpen()')
        p.locator('#balance-tabs').get_by_role('button',name='Spawn Zones',exact=True).click()
        row=lambda r:p.locator(f'tr[data-identity="{r["spawnId"]}"]')
        rarity=lambda r:row(r).locator('select[aria-label="Monster rarity · effective level"]')
        rarity(a).wait_for()
        self.assertEqual(rarity(a).locator('option').evaluate_all('(xs)=>xs.map(x=>x.value)'),list(TIERS))
        self.assertEqual(rarity(a).input_value(),'rare')
        self.assertEqual(rarity(legacy).locator('option').evaluate_all('(xs)=>xs.map(x=>x.value)'),['origin'])
        new=next(r for r in self.data['monsters'] if r['id']!=a['balanceId'])
        row(a).locator('td').first.locator('select').select_option(new['id'])
        self.assertEqual(rarity(a).input_value(),'rare')
        self.assertIn(f'Effective Lv.{new["level"]+18}',rarity(a).get_attribute('title'))
        rarity(a).select_option('hero')
        rarity(b).select_option('uncommon')
        self.assertIn(f'Uncommon · Lv.{b["level"]+8}',rarity(b).locator('option:checked').inner_text())
        p.locator('#balance-save').click()
        p.wait_for_function("document.getElementById('balance-status').textContent.startsWith('Saved')")
        saved={r['spawnId']:r for r in self.store.studio_catalog()['records']}
        self.assertEqual((saved[a['spawnId']]['balanceId'],saved[a['spawnId']]['rarity']),(new['id'],'hero'))
        self.assertEqual(saved[b['spawnId']]['rarity'],'uncommon')
        self.assertEqual(rarity(a).input_value(),'hero')
