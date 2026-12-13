"""M806: authoring, legacy axe migration and actual domain modules with API doubles."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from urllib.parse import urlparse
import json, shutil, sqlite3, subprocess, sys, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import gathering, wood_carry
from mechanics.catalog import snapshot
from api.read_dispatch import dispatch
from api.write_dispatch import dispatch_post
from services import game_balance, location_streaming_config
from services.sound_environment import SoundEnvironment, source_digest, RUNTIME
from weapon_store import WeaponStore
from sqlite_connection import ClosingConnection

class GatheringTests(unittest.TestCase):
    def test_domain_and_contact(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/gathering_m806.lua')],cwd=ROOT,check=True,timeout=10)

    def test_authoring_and_conflict(self):
        gathering.verify()
        original=gathering.load()
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            for path in (gathering.SOURCE,gathering.OUTPUT):
                (root/path).parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(ROOT/path,root/path)
            with patch.object(gathering,'load',lambda root_arg=root:gathering.validate(json.loads((root_arg/gathering.SOURCE).read_text()))),patch.object(gathering,'save',lambda values,expected,_save=gathering.save:_save(values,expected,root)):
                status,data=dispatch(urlparse('/api/mechanics/gathering-settings'),{},lambda:{})
                self.assertEqual(status,200)
                new={**original,'ResourceHP':7,'ImpactDegrees':180,'ImpactSpreadDegrees':360}
                def save(v,expected=original):return dispatch_post('/api/mechanics/gathering-settings',lambda:{'settings':v,'expected':expected},{})
                self.assertEqual(save(new)[0],200);gathering.verify(root)
                self.assertEqual(save(new)[0],409)
                self.assertNotIn('ReachStuds',data['settings'])
                self.assertNotIn('ReachStuds',data['limits'])
                self.assertEqual(save({**new,'ReachStuds':7},new)[0],400)
                self.assertEqual(save({**new,'RewardQuantity':True},new)[0],400)
                (root/gathering.OUTPUT).write_text('stale')
                with self.assertRaisesRegex(ValueError,'stale'):gathering.verify(root)
        card=[d for d in snapshot()['domains'] if d['id']=='gathering'][0]['items'][0]
        self.assertEqual(card['id'],'woodcutting');self.assertEqual(card['group'],'Trees')
        self.assertTrue(all((ROOT/x['path']).is_file() for x in card['sources']))

    def test_existing_asset_migration_preserves_publication(self):
        # Minimal real SQLite schema via the production store; recreate old registration.
        with TemporaryDirectory() as tmp:
            root=Path(tmp);store=WeaponStore(root)
            # Keep raw tuple rows for exact comparisons, but close every SQLite handle on exit.
            if not (ROOT/'.control-center/game1.db').is_file(): self.skipTest('Project database not present')
            with sqlite3.connect(ROOT/'.control-center/game1.db', factory=ClosingConnection) as old, \
                 sqlite3.connect(store.db, factory=ClosingConnection) as new:
                old.backup(new)
            for connection in (old, new):
                with self.assertRaises(sqlite3.ProgrammingError):
                    connection.execute('SELECT 1')
            with sqlite3.connect(store.db, factory=ClosingConnection) as db:
                db.execute("UPDATE weapons SET weapon_type='sword' WHERE slug='newbie_axe'")
                db.execute("DELETE FROM project_settings WHERE key='m806_axe_migrated'")
                before=db.execute("SELECT * FROM weapons ORDER BY slug").fetchall()
                columns=[c[1] for c in db.execute('PRAGMA table_info(weapons)')]
            with self.assertRaises(sqlite3.ProgrammingError):
                db.execute('SELECT 1')
            migrated=WeaponStore(root)
            with sqlite3.connect(migrated.db, factory=ClosingConnection) as db:
                after=db.execute("SELECT * FROM weapons ORDER BY slug").fetchall()
            with self.assertRaises(sqlite3.ProgrammingError):
                db.execute('SELECT 1')
            expected=[tuple('axe' if k=='weapon_type' and row[columns.index('slug')]=='newbie_axe' else value for k,value in zip(columns,row)) for row in before]
            self.assertEqual(expected,after)
            WeaponStore(root)
            with sqlite3.connect(migrated.db, factory=ClosingConnection) as db:
                self.assertEqual(after,db.execute('SELECT * FROM weapons ORDER BY slug').fetchall())
            with self.assertRaises(sqlite3.ProgrammingError):
                db.execute('SELECT 1')

    def test_balance_animation_and_lod(self):
        data=game_balance.load();game_balance.validate(data)
        row=next(x for x in data['weapons'] if x['id']==data['weaponBindings']['newbie_axe'])
        self.assertEqual(row['type'],'axe');self.assertIn('gatheringPower',row)
        manifest=json.loads((ROOT/'assets/manifests/weapons.json').read_text())
        self.assertEqual(next(x for x in manifest['attackMovement'] if x['weaponType']=='axe')['animationSet'],'1hs')
        axe=next(x for x in manifest['items'] if x['slug']=='newbie_axe')
        self.assertEqual(axe['weapon_type'],'axe');self.assertIn('.1hs.',axe['server_storage_path'])
        self.assertEqual(location_streaming_config.runtime_mode({'modes':{'christmas_tree_03':'lod2'}},'christmas_tree_03'),'off')
        env=SoundEnvironment(ROOT,None,None);resolved=json.loads((ROOT/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
        self.assertEqual(resolved['sourceDigest'],source_digest(env.load(),env.zones()))
        self.assertIn('axe',env.load()['equipment']['equip'])
        attack=(ROOT/'src/server/combat/AttackService.luau').read_text()
        self.assertLess(attack.index('AttackDamageResolver.Apply'),attack.index('GatheringService.TryHit'))
        self.assertIn('not session.gatheringContact',attack)
        self.assertNotIn('OnServerEvent',(ROOT/'src/server/inventory/ItemInventoryService.luau').read_text())

try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright=None

@unittest.skipUnless(sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class GatheringBrowser(unittest.TestCase):
    def test_settings_real_ui_and_api(self):
        import re
        static=ROOT/'system/control-center/static'
        html=re.sub(r'<script src="[^"]*"></script>|<link rel="stylesheet" href="[^"]*">','',(static/'index.html').read_text())
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            for path in (gathering.SOURCE,gathering.OUTPUT):
                (root/path).parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(ROOT/path,root/path)
            for path in (wood_carry.SOURCE,wood_carry.OUTPUT):
                (root/path).parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(ROOT/path,root/path)
            carry_load,carry_save=wood_carry.load,wood_carry.save
            load,save=gathering.load,gathering.save
            def route(url,method,body):
                with patch.object(gathering,'load',lambda root_arg=root:load(root_arg)),patch.object(gathering,'save',lambda values,expected:save(values,expected,root)),patch.object(wood_carry,'load',lambda root_arg=root:carry_load(root_arg)),patch.object(wood_carry,'save',lambda values,expected:carry_save(values,expected,root)):
                    if method=='GET':return list(dispatch(urlparse(url),{},lambda:{}))
                    return list(dispatch_post(url,lambda:json.loads(body),{}))
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox'])
                page=browser.new_page(viewport={'width':1200,'height':800});page.set_default_timeout(5000)
                errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
                page.expose_function('fixtureRequest',route);page.set_content(html)
                page.add_style_tag(path=static/'mechanics.css')
                page.add_script_tag(content="window.fetch=async (url,opts)=>{const [s,d]=await fixtureRequest(url,opts?.method||'GET',opts?.body||'{}');return {ok:s===200,status:s,json:async()=>d}}; document.getElementById('mechanics-view').hidden=false; document.getElementById('mechanics-view').style.display='block';")
                page.add_script_tag(path=static/'mechanics.js');page.evaluate('game1MechanicsLoad()')
                page.locator('#mx-tab-gathering').click(force=True);page.locator('[data-id=woodcutting] summary').click(force=True)
                field=page.locator('input[name=ResourceHP]');field.fill('8',force=True)
                self.assertEqual(page.locator('input[name=ReachStuds]').count(),0)
                for key,value in [('ImpactDegrees','180'),('ImpactSpreadDegrees','360')]:
                    angle=page.locator(f'input[name={key}]')
                    self.assertIsNone(angle.get_attribute('max'));angle.fill(value,force=True)
                page.get_by_role('button',name='Save',exact=True).click(force=True)
                page.wait_for_function("document.getElementById('mechanics-status').textContent.includes('Gathering saved')")
                self.assertEqual(load(root)['ResourceHP'],8);gathering.verify(root)
                self.assertEqual(page.locator('#mx-tab-gathering').inner_text().split('\n')[0],'Farm')
                self.assertEqual(load(root)['ImpactDegrees'],180)
                self.assertEqual(load(root)['ImpactSpreadDegrees'],360)
                page.locator('input[name=BackOffset]').fill('1.25',force=True)
                page.locator('input[name=HorizontalGap]').fill('0.12',force=True)
                page.get_by_role('button',name='Save carry',exact=True).click(force=True)
                page.wait_for_function("document.getElementById('mechanics-status').textContent.includes('Wood carry saved')")
                self.assertEqual(carry_load(root)['BackOffset'],1.25)
                self.assertEqual(carry_load(root)['HorizontalGap'],.12)
                wood_carry.verify(root)
                self.assertFalse(errors,errors);browser.close()

if __name__=='__main__':unittest.main()
