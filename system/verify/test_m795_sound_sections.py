"""M795: browser navigation against the actual existing stores; no cloud requests."""
import json
from pathlib import Path
import shutil
import unittest
from urllib.parse import urlparse

import test_m748_sound_timelines as fixture
from test_m747_sound_catalog import wav
from api import sounds
from location_store import LocationStore

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright = None


class SoundSectionContract(unittest.TestCase):
    def test_existing_zone_route_and_view_identity(self):
        html = (STATIC/'index.html').read_text(encoding='utf8')
        self.assertIn('id="nav-locations"', html)
        self.assertIn('<b>zones</b><small>volume registry', html)
        self.assertIn('id="locations-view"', html)
        self.assertIn("locations:'Zones'", (STATIC/'character-assets.js').read_text(encoding='utf8'))
        self.assertIn("'/api/locations/register'", (STATIC/'locations.js').read_text(encoding='utf8'))
        for name in ('sounds.js', 'sound-interactions.js', 'sound-timelines.js', 'sounds.css', 'locations.js'):
            self.assertIn(name+'?v='+({'sounds.js':'interactions-1','sound-interactions.js':'1','sound-timelines.js':'8337','sounds.css':'interactions-1','locations.js':'797'}[name]), html)


@unittest.skipUnless(sync_playwright and shutil.which('chromium'), 'Optional browser regression requires Playwright and Chromium')
class SoundSectionsBrowser(unittest.TestCase):
    def setUp(self):
        self.f = fixture.SoundTimelineTest(); self.f.setUp(); self.addCleanup(self.f.doCleanups)
        self.common = self.f.register()
        self.unique = self.f.register(owner='guardian_01', value=1)
        self.other = self.f.register(owner='guardian_02', value=2)
        self.hit = self.f.register(event='hit', value=3)
        self.deps = dict(sounds=self.f.catalog, sound_timelines=self.f.timeline, publication_config=lambda: self.f.config)
        self.calls = []
        self.errors = []
        pw = sync_playwright().start(); self.addCleanup(pw.stop)
        browser = pw.chromium.launch(executable_path=shutil.which('chromium'), args=['--no-sandbox']); self.addCleanup(browser.close)
        self.page = browser.new_page(); self.page.set_default_timeout(5000)
        self.page.on('pageerror', lambda e: self.errors.append(str(e)))
        html = (STATIC/'index.html').read_text(encoding='utf8')
        content = '<div id="sounds-view">'+html.split('<div id="sounds-view" hidden>',1)[1].split('<div id="timelines-view"',1)[0]+'<div id="locations-view"></div>'
        self.page.set_content(content)
        self.page.expose_function('game1TestRequest', self.request)
        self.page.evaluate('''() => {window.fetch = async (path, options={}) => {const result=await game1TestRequest(path,options.method||'GET', options.body?JSON.parse(options.body):null);return {ok:result[0]>=200&&result[0]<300,status:result[0],json:async()=>result[1]}};window.toast=()=>{}}''')
        self.page.add_style_tag(path=str(STATIC/'sounds.css'))
        for name in ('sound-timelines.js','sound-interactions.js','sounds.js'):
            self.page.add_script_tag(path=str(STATIC/name))
        self.page.evaluate('game1SoundsLoad()')
        self.page.wait_for_function("document.querySelector('#sounds-status').textContent.startsWith('Ready')")
    def request(self, path, method, body):
        parsed = urlparse(path)
        self.calls.append((method, parsed.path))
        if parsed.path.startswith('/api/locations'):
            try:
                return (200, self.locations.snapshot()) if method == 'GET' else (200, getattr(self.locations, parsed.path.rsplit('/',1)[1])(body))
            except Exception as exc:
                return (400, {'error':str(exc)})
        result = sounds.read(parsed, self.deps) if method == 'GET' else sounds.write(parsed.path, lambda: body, self.deps)
        return result or (404, {'error':parsed.path})
    def tearDown(self): self.assertEqual(self.errors, [])
    def go(self, section): self.page.locator(f'[data-sound-page={section}]').click()
    def test_library_all_owners_and_registration(self):
        p=self.page
        self.assertEqual(p.locator('.sound-row').count(),4)
        self.assertEqual(p.locator('#sounds-owner').input_value(),'')
        self.assertEqual(p.locator('#sounds-library-owner').input_value(),'all')
        self.assertNotIn(('GET','/api/sounds/timelines'),self.calls)
        p.locator('#sounds-library-owner').select_option('monster:guardian_02')
        self.assertEqual(p.locator('.sound-row').count(),1)
        self.assertEqual(p.locator('#sounds-owner').input_value(),'')
        p.locator('#sounds-owner').select_option('guardian_01')
        p.locator('#sounds-file').set_input_files({'name':'guardian_01_roar_death_01.wav','mimeType':'audio/wav','buffer':wav(value=4)})
        self.assertEqual(p.locator('#sounds-filename').inner_text(),'guardian_01_roar_death_01.wav')
        p.locator('#sounds-submit').click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Registered') && document.querySelectorAll('.sound-row').length===1")
        row=next(r for r in self.f.catalog.snapshot(self.f.config)['items'] if r['filename']=='guardian_01_roar_death_01.wav')
        self.assertEqual(row['owner'],'guardian_01')
        self.assertEqual(p.locator('#sounds-library-owner').input_value(),'all')
        p.locator('#sounds-filter').select_option('')
        self.assertEqual(p.locator('.sound-row').count(),5)
        self.assertFalse(any(path.endswith('/publish') for _,path in self.calls))
        self.assertEqual(self.f.catalog.row(self.common['id'])['owner'],'')
    def test_unpublished_wav_replacement_confirm_cancel(self):
        p=self.page
        draft=self.f.register(owner='guardian_01',name='draft',value=11,approve=False)
        original=self.f.catalog.row(draft['id'])
        p.evaluate('game1SoundsLoad()')
        p.wait_for_function("document.querySelector('#sounds-status').textContent.startsWith('Ready')")
        p.locator('#sounds-file').set_input_files({'name':draft['filename'],'mimeType':'audio/wav','buffer':wav(value=12)})
        self.assertEqual(p.locator('#sounds-owner').input_value(),'guardian_01')
        self.assertEqual(p.locator('#sounds-submit').inner_text(),'Replace WAV…')
        self.assertIn('Already registered',p.locator('#sounds-replacement-hint').inner_text())
        before=self.calls.count(('POST','/api/sounds/register'))
        p.once('dialog',lambda dialog:dialog.dismiss());p.locator('#sounds-submit').click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent==='Replacement cancelled.'")
        self.assertEqual(self.calls.count(('POST','/api/sounds/register')),before)
        self.assertEqual(self.f.catalog.row(draft['id']),original)
        p.once('dialog',lambda dialog:dialog.accept());p.locator('#sounds-submit').click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Replaced ·') && !document.querySelector('#sounds-submit').disabled")
        after=self.f.catalog.row(draft['id'])
        self.assertNotEqual(after['sha'],original['sha']);self.assertEqual(after['filename'],original['filename'])
        self.assertEqual(p.locator('#sounds-submit').inner_text(),'Register')
        p.locator('#sounds-file').set_input_files({'name':self.common['filename'],'mimeType':'audio/wav','buffer':wav(value=13)})
        self.assertEqual(p.locator('#sounds-submit').inner_text(),'Replace WAV…')
        self.assertIn('Already published',p.locator('#sounds-replacement-hint').inner_text())
        p.once('dialog',lambda dialog:dialog.accept());p.locator('#sounds-submit').click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Replaced ·') && !document.querySelector('#sounds-submit').disabled")
        self.assertIn('Active Audio ID 900',p.locator(f".sound-row[data-id='{self.common['id']}']").inner_text())
        self.assertFalse(any(path.endswith('/publish') for _,path in self.calls))
    def test_separate_binding_surfaces_and_unsaved_draft(self):
        p=self.page; self.go('animations')
        p.locator('#sound-timeline-add').wait_for()
        p.locator('#sound-timeline-clip').select_option(self.f.key)
        p.locator('#sound-timeline-add').click()
        p.locator('[data-marker] [data-time]').fill('35')
        p.locator('[data-marker] [data-time]').press('Tab')
        self.assertTrue(p.locator('#sound-timeline-gameplay').is_hidden())
        self.go('library'); self.assertTrue(p.locator('#sound-timeline-panel').is_hidden())
        self.assertEqual(p.locator('#sounds-owner').input_value(),'')
        self.go('gameplay'); p.locator('[data-event=hit]').wait_for()
        self.assertTrue(p.locator('#sound-timeline-editor').is_hidden())
        p.locator('[data-event=hit] summary').click()
        p.locator('[data-event=hit] [data-cue=group]').select_option(':heavy:hit')
        p.locator('#sound-timeline-save-events').click()
        p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved gameplay sounds')")
        self.go('animations')
        self.assertEqual(p.locator('[data-marker] [data-time]').input_value(),'35')
        p.locator('#sound-timeline-duration').fill('1')
        p.locator('#sound-timeline-duration').press('Tab')
        p.locator('#sound-timeline-save').click()
        p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved ·')")
        self.assertAlmostEqual(self.f.timeline.snapshot()['bindings'][self.f.key]['markers'][0]['normalizedTime'],.35)
        self.assertEqual(self.f.timeline.snapshot()['events']['guardian_01']['hit']['group'],':heavy:hit')
        self.assertEqual(p.locator('#sounds-binding-owner').input_value(),'guardian_01')
        self.assertEqual(p.locator('#sound-timeline-clip').input_value(),self.f.key)
        self.assertTrue(p.locator('.sound-nav').get_by_role('button',name='Assets',exact=True).is_disabled())
        self.assertTrue(p.locator('.sound-nav').get_by_role('button',name='Materials',exact=True).is_enabled())
    def test_owner_switch_guard_and_reassign_identity(self):
        p=self.page; self.go('animations')
        p.locator('#sound-timeline-add').wait_for()
        p.locator('#sound-timeline-clip').select_option(self.f.key)
        p.locator('#sound-timeline-add').click()
        p.once('dialog',lambda dialog:dialog.dismiss())
        p.locator('#sounds-binding-owner').select_option('guardian_02')
        self.assertEqual(p.locator('#sounds-binding-owner').input_value(),'guardian_01')
        self.assertEqual(p.locator('[data-marker]').count(),1)
        self.go('library')
        row=p.locator(f'.sound-row[data-id="{self.other["id"]}"]')
        row.locator('[data-action=move]').click()
        row.locator('[data-move=owner]').select_option('')
        row.locator('[data-move=name]').fill('heavy_other')
        row.locator('[data-action=move-save]').click()
        self.assertIn('unsaved sound bindings',row.locator('[data-move-feedback]').inner_text())
        self.assertNotIn(('POST','/api/sounds/reassign'),self.calls)
        self.go('animations');p.once('dialog',lambda dialog:dialog.accept())
        p.locator('#sounds-binding-owner').select_option('guardian_02')
        p.wait_for_function("document.querySelector('#sound-timeline-status').textContent==='Ready'")
        self.go('library')
        # Return to the previously opened reassignment editor. No binding is saved.
        original=self.f.catalog.row(self.other['id'])
        row.locator('[data-action=move-save]').click()
        p.wait_for_function("document.querySelector('#sounds-status').textContent.startsWith('Reassigned')")
        result=self.f.catalog.row(self.other['id'])
        self.assertEqual(result['filename'],'heavy_other_step_01.wav')
        self.assertEqual(result['sha'],original['sha'])
        self.assertEqual(result['profile'],original['profile'])
        current=next(r for r in self.f.catalog.snapshot(self.f.config)['items'] if r['id']==self.other['id'])
        self.assertEqual(current['asset_id'],'902')
        self.assertEqual(current['owner'],'')
    def test_zone_display_round_trip(self):
        def bridge(action, **kw): return {'placeId':42,'markerPath':'Workspace.system.Game1Authoring.Locations.zone','synchronized':True}
        self.locations=LocationStore(self.f.root,bridge)
        row=self.locations.register({'locationId':'location-123456789abc','name':'Start Village','placeId':42,'parts':[{'shape':'Block','size':[10,20,10],'worldCFrame':[0,2,0,1,0,0,0,1,0,0,0,1]}]})['record']
        p=self.page;p.add_script_tag(path=str(STATIC/'locations.js'));p.evaluate('game1LocationsLoad()')
        p.locator('[data-location-id]').click()
        self.assertEqual(p.locator('#locations-view h2').inner_text(),'zones')
        self.assertEqual(p.locator('#location-id').input_value(),row['locationId'])
        p.locator('#location-name').fill('Village')
        p.locator('#location-save').click()
        p.wait_for_function("document.querySelector('#location-operation').textContent.includes('zone saved')")
        saved=self.locations.snapshot()['records'][0]
        self.assertEqual(saved['locationId'],row['locationId']); self.assertEqual(saved['parts'],row['parts']); self.assertEqual(saved['name'],'Village')

    def test_zone_create_delete_failure_and_retry(self):
        calls = []
        offline = False
        parts = [{'shape':'Block','size':[10,20,10],'worldCFrame':[0,2,0,1,0,0,0,1,0,0,0,1]}]
        def bridge(action, **kw):
            calls.append(action)
            if offline and action == 'delete': raise RuntimeError('Studio offline')
            return {'placeId':42,'markerPath':'Workspace.system.Game1Authoring.Locations.zone',
                    'synchronized':True,'captured':True,'parts':parts,'deleted':True}
        self.locations=LocationStore(self.f.root,bridge)
        p=self.page; p.add_script_tag(path=str(STATIC/'locations.js')); p.evaluate('game1LocationsLoad()')
        p.locator('#location-name').fill('Test Forest')
        p.locator('#location-capture').click()
        p.wait_for_function("document.querySelector('#location-operation').textContent.includes('volumes ready')")
        p.locator('#location-save').click()
        p.wait_for_function("document.querySelector('#location-operation').textContent.includes('zone saved')")
        self.assertEqual(self.locations.snapshot()['recordCount'],1)
        offline=True
        p.once('dialog',lambda dialog:dialog.accept()); p.locator('#location-delete').click()
        p.wait_for_function("document.querySelector('#location-operation').textContent.includes('Studio offline')")
        self.assertEqual(self.locations.snapshot()['recordCount'],1)
        self.assertEqual(p.locator('[data-location-id]').count(),1)
        offline=False
        p.once('dialog',lambda dialog:dialog.accept()); p.locator('#location-delete').click()
        p.wait_for_function("document.querySelector('#location-operation strong').textContent==='deleted'")
        self.assertEqual(self.locations.snapshot()['recordCount'],0)
        self.assertEqual(calls,['capture','upsert','delete','delete'])
