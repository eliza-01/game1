"""M733: real DOM table layout, live draft identity and hidden internal map key."""
import json
from pathlib import Path
import shutil
import unittest
import test_m560_studio_monster_spawns as fixtures

ROOT=Path(__file__).resolve().parents[2]
STATIC=ROOT/'system/control-center/static'

class MapKeyM733(unittest.TestCase):
    setUp=fixtures.StudioSpawnTests.setUp
    def test_map_key_default_and_existing_identity(self):
        saved=self.store.studio_apply(self.payload)['record']
        self.assertEqual(saved['mapKey'],'main')
        old=self.store.studio_apply({**self.payload,'spawnId':'spawn-987654321abc','mapKey':'other'})['record']
        updated=self.store.studio_apply({**old,'action':'apply','expectedUpdatedAtUtc':old['updatedAtUtc'],'maxAlive':7})['record']
        self.assertEqual(updated['mapKey'],'other')
        form=(ROOT/'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau').read_text(encoding='utf8')
        self.assertNotIn('Map key',form)
        self.assertIn('mapKey = d.mapKey',form)
        self.assertIn('table.clone(existing)',form)
        ui=(STATIC/'game-balance.js').read_text(encoding='utf8')
        self.assertNotIn('r.mapKey',ui)

try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright=None

@unittest.skipUnless(sync_playwright and shutil.which('chromium'),'Optional real-browser regression requires Playwright and Chromium')
class DatabaseColumnsM733(unittest.TestCase):
    def setUp(self):
        pw=sync_playwright().start();self.addCleanup(pw.stop)
        browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox']);self.addCleanup(browser.close)
        self.page=browser.new_page();self.page.set_default_timeout(5000)
        self.errors=[];self.page.on('pageerror',lambda e:self.errors.append(str(e)))
        # about:blank fixture has no origin storage; emulate only the Storage API.
        self.page.evaluate("Object.defineProperty(window,'localStorage',{value:{data:new Map(),getItem(k){return this.data.get(k)??null},setItem(k,v){this.data.set(k,v)}}})")
    def tearDown(self):
        self.assertEqual(self.errors,[])
    def load(self,name):
        self.page.add_script_tag(path=str(STATIC/name))
    def test_sort_drag_storage_and_live_controls(self):
        p=self.page
        p.set_content('''<table><thead><tr><th>ID</th><th>HP</th><th>Enabled</th><th></th></tr></thead><tbody>
        <tr id="a"><td>Wolf</td><td><input type="number" value="100"></td><td><input type="checkbox" checked></td><td>Action A</td></tr>
        <tr id="b"><td>Toad</td><td><input type="number" value="9"></td><td><input type="checkbox"></td><td>Action B</td></tr>
        <tr id="c"><td></td><td><input type="number" value="20"></td><td><input type="checkbox" checked></td><td>Action C</td></tr></tbody></table>''')
        p.evaluate("localStorage.setItem('game1.database.monsters.columns.v1',JSON.stringify({order:['hp','id','hp','retired'],sortKey:'hp'}))")
        self.load('database-table.js')
        p.evaluate("window.input=document.querySelector('#a input');window.edits=0;input.oninput=()=>edits++;game1DatabaseTable.attach(document.querySelector('tbody'),'monsters',['id','hp','aggressive','actions'])")
        order=lambda:p.locator('tbody tr').evaluate_all('(rs)=>rs.map(r=>r.id)')
        headers=lambda:p.locator('th').evaluate_all('(hs)=>hs.map(h=>h.dataset.column||"actions")')
        self.assertEqual(headers(),['hp','id','aggressive','actions']);self.assertEqual(order(),['b','c','a'])
        p.locator('th[data-column=hp] .db-col-sort').click();self.assertEqual(order(),['a','c','b'])
        p.locator('th[data-column=aggressive] .db-col-sort').click();self.assertEqual(order(),['b','a','c'])
        p.locator('th[data-column=id] .db-col-sort').click();self.assertEqual(order(),['b','a','c'])
        p.locator('th[data-column=id] .db-col-sort').click();self.assertEqual(order(),['a','b','c'])
        p.locator('th[data-column=hp] .db-col-grip').focus();p.keyboard.press('Alt+ArrowRight')
        self.assertEqual(headers(),['id','hp','aggressive','actions'])
        p.locator('th[data-column=aggressive] .db-col-grip').drag_to(p.locator('th[data-column=id]'),target_position={'x':2,'y':5})
        self.assertEqual(headers(),['aggressive','id','hp','actions'])
        self.assertTrue(p.evaluate("input===document.querySelector('#a input[type=number]')"))
        p.locator('#a input[type=number]').fill('2');self.assertEqual(p.evaluate('edits'),1)
        self.assertEqual(p.evaluate("JSON.parse(localStorage.getItem('game1.database.monsters.columns.v1')).order"),['aggressive','id','hp'])
    def test_database_tabs_xp_and_saved_identity(self):
        p=self.page
        ids=['balance-tabs','balance-content','balance-save','balance-status','balance-reload','balance-movement-disclosure','database-view','balance-panel','database-history-panel','balance-logs-panel','nav-balance','nav-asset-audit','nav-balance-logs','balance-logs-refresh']
        p.set_content(''.join(f'<button id="{i}"></button>' if i in ['balance-save','balance-reload'] else f'<div id="{i}"></div>' for i in ids)+'<input id="balance-search">')
        data=json.loads((ROOT/'config/balance/gameplay.json').read_text(encoding='utf8'))
        snap={'balance':data,'revision':'test','monsterModels':[],'stubModels':[],'weaponModels':[], 'weaponRarities':['common','uncommon','rare','mystic','immortal','hero'], 'monsterRarityLimits':{'tiers':['origin','uncommon','rare','mystic','immortal','hero'],'baseLevelCap':35,'maxOffset':49,'maxEffectiveLevel':84}}
        spawn={'records':[dict(spawnId='spawn-123456789abc',placeId=42,mapKey='main',position=dict(x=1,y=2,z=3),balanceId=data['monsters'][0]['id'],spawnRadius=20,maxAlive=3,aggressive=True,deathChase=False,homeRadiusStuds=140,respawnSeconds=10,enabled=True)],'species':[dict(key='toad',nameEn='Toad',levels=[data['monsters'][0]])], 'monsterRarityLimits':snap['monsterRarityLimits'], 'monsterRarityOffsets':data['monsterRarityOffsets']}
        p.evaluate('''([s,z])=>{window.$=id=>document.getElementById(id);window.snap=s;window.zones=z;window.saved=null;window.game1RenderCharacterStartup=()=>{};window.request=async(url,opt)=>{if(url==='/api/balance'){if(opt){saved=JSON.parse(opt.body);snap.balance=saved.balance;zones.monsterRarityOffsets=snap.balance.monsterRarityOffsets}return snap}if(url==='/api/monster-spawns/catalog')return zones;if(url==='/api/rescue-routes')return {maps:{}};throw Error(url)}}''',[snap,spawn])
        for name in ['database-table.js','monster-model-editor.js','skill-editor.js','game-balance.js']:self.load(name)
        p.evaluate('game1BalanceOpen()')
        def tab(name):
            p.locator('#balance-tabs').get_by_role('button',name=name,exact=True).click()
            p.locator('#balance-content th[data-column]').first.wait_for()
        tab('Levels')
        p.locator('th[data-column=level] .db-col-sort').click();p.locator('th[data-column=level] .db-col-sort').click()
        p.locator('th[data-column=totalXp] .db-col-grip').focus();p.keyboard.press('Alt+ArrowLeft')
        p.evaluate('''()=>{const table=document.querySelector('#balance-content table'),idx=k=>Array.from(table.tHead.rows[0].cells).findIndex(h=>h.dataset.column===k),row=n=>Array.from(table.tBodies[0].rows).find(r=>r.cells[idx('level')].textContent===String(n));const input=row(1).cells[idx('xpNext')].querySelector('input');input.value='1000';input.dispatchEvent(new Event('input'));if(row(2).cells[idx('totalXp')].textContent!=='1000'||row(3).cells[idx('totalXp')].textContent!=='1125')throw Error('XP attached to wrong level')}''')
        p.locator('#balance-save').click();p.wait_for_function('saved!==null')
        self.assertEqual(p.evaluate('saved.balance.levels.slice(0,3).map(r=>[r.level,r.xpNext])'),[[1,1000],[2,125],[3,220]])
        tab('Monsters')
        p.locator('.balance-rarity summary').click()
        p.locator('[data-rarity-offset=uncommon]').fill('8')
        self.assertIn('Lv. 9–43',p.locator('.balance-rarity').inner_text())
        self.assertTrue(p.locator('[data-rarity-offset=origin]').is_disabled())
        p.locator('#balance-save').click();p.wait_for_function('saved.balance.monsterRarityOffsets.uncommon===8')
        self.assertEqual(p.evaluate('saved.balance.monsters.length'),70)
        for name in ['Monsters','Weapons','Armor','Weapon bindings','Skills','Spawn Zones','Rescue Routes']:tab(name)
        tab('Skills');p.locator('.database-skill-tabs').get_by_role('button',name='Debuff',exact=True).click();p.locator('th[data-column=duration]').wait_for();p.locator('.database-skill-tabs').get_by_role('button',name='Monster',exact=True).click();p.locator('th[data-column=skill]').first.wait_for()
        tab('Levels');self.assertEqual(p.locator('th[data-column=level]').get_attribute('aria-sort'),'descending');self.assertEqual(p.locator('th[data-column]').evaluate_all('(hs)=>hs.map(h=>h.dataset.column)'),['level','hp','attackBonus','totalXp','xpNext'])
        tab('Spawn Zones');self.assertNotIn('main',p.locator('#balance-content table').inner_text())
        self.assertEqual(p.locator('th[data-column=placeId] .db-col-sort').inner_text(),'Place')
