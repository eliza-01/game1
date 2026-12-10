"""M803a: restore M802i behavior without touching NPC, animation or combat timing."""
import shutil
import subprocess
import unittest
from pathlib import Path

import test_m798_actor_sound as actor
import test_m795_sound_sections as browser

ROOT=Path(__file__).resolve().parents[2]
KEY='character__human_male|human_male__attack'
SWORD=':sword:attack'
DAGGER=':dagger:attack'

class WeaponSoundOverrides(unittest.TestCase):
    def setUp(self):
        self.f=actor.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        actor.add_subjects(self.f)
        self.sword=self.f.register(event='attack',name='sword')
        self.dagger=self.f.register(event='attack',name='dagger',value=1)
    def cue(self):
        return dict(self.f.marker(event='attack',group=SWORD),weaponOverrides={'dagger':dict(group=DAGGER,variant=self.dagger['filename'],gain=.5)})
    def save(self,cue,key=KEY):
        return self.f.timeline.save_clip(dict(key=key,duration=1,markers=[cue]))
    def marker(self):
        return self.f.runtime()['character__human_male']['clips']['302']['markers'][0]
    def test_roundtrip_export_preview_and_reassign(self):
        before=self.f.combat.manifest_path.read_bytes()
        self.save(self.f.marker(event='attack',group=SWORD))
        self.assertNotIn('weaponOverrides',self.marker())
        snap=self.save(self.cue());m=self.marker()
        self.assertEqual(len(snap['bindings'][KEY]['markers']),1)
        self.assertEqual(m['variants'][0]['assetId'],'900')
        self.assertEqual(m['weaponOverrides']['dagger']['variants'][0]['assetId'],'901')
        self.assertEqual(m['weaponOverrides']['dagger']['variants'][0]['volume'],.5)
        self.assertEqual(m['time'],.2)
        self.assertEqual(self.f.combat.manifest_path.read_bytes(),before)
        def bridge(session,defs):
            self.assertEqual(len(defs),1);self.assertEqual(defs[0]['variants'][0]['assetId'],'900');return {'duration':1}
        self.f.timeline.open(dict(key=KEY,duration=1,markers=[self.cue()]),bridge)
        with self.assertRaisesRegex(ValueError,'Sound is used'):
            self.f.timeline.reassign(dict(id=self.dagger['id'],owner='guardian_01'))
    def test_pending_override_falls_back_and_radius_includes_approved_override(self):
        self.f.register(event='attack',name='pending',value=2,approve=False)
        m=self.cue();m['weaponOverrides']['dagger']=dict(group=':pending:attack',gain=1)
        self.save(m);self.assertNotIn('weaponOverrides',self.marker())
        self.assertEqual(self.marker()['variants'][0]['assetId'],'900')
        m['weaponOverrides']['dagger']=dict(group=DAGGER,gain=1);m['group']=':pending:attack'
        self.save(m);self.assertEqual(self.marker()['variants'],[])
        self.assertEqual(self.marker()['weaponOverrides']['dagger']['variants'][0]['assetId'],'901')
        self.assertGreater(self.f.runtime()['character__human_male']['clipRadius'],0)
    def test_invalid_weapon_event_owner_and_gain(self):
        for overrides in ({'1hs':dict(group=DAGGER)},{'dagger':dict(group=DAGGER,gain=3)}, {'dagger':dict(group=DAGGER,event='release')}, {'dagger':dict(group=':missing:attack')}, []):
            m=dict(self.cue(),weaponOverrides=overrides)
            with self.assertRaises(ValueError):self.save(m)
        with self.assertRaises(ValueError):self.save(self.cue(),'guardian_01|guardian_01__attack')
        self.f.register(event='step',value=3)
        with self.assertRaises(ValueError):self.save(dict(self.f.marker(),weaponOverrides={'dagger':dict(group=':heavy:step')}),'character__human_male|human_common__run')
        self.assertFalse(self.f.timeline.path.exists())
    def test_controller_captured_weapon_and_terminal(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/weapon_sound_m803a.lua')],cwd=ROOT,check=True,timeout=15)

@unittest.skipUnless(browser.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class WeaponSoundBrowser(unittest.TestCase):
    def setUp(self):
        self.b=browser.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups)
        actor.add_subjects(self.b.f)
        self.b.f.register(event='attack',name='sword',value=11)
        self.b.f.register(event='attack',name='dagger',value=12)
        self.p=self.b.page;self.p.evaluate('game1SoundsLoad()');self.p.wait_for_function("document.querySelector('#sounds-owner option[value=character__human_male]')")
    def tearDown(self): self.assertEqual(self.b.errors,[])
    def test_edit_save_reload_clear_and_hide(self):
        p=self.p;self.b.go('animations-characters');p.locator('#sounds-binding-owner').select_option('character__human_male')
        p.locator(f'#sound-timeline-clip option[value="{KEY}"]').wait_for(state='attached');p.locator('#sound-timeline-clip').select_option(KEY)
        p.locator('#sound-timeline-add').click();p.locator('#sound-timeline-duration').fill('1');p.locator('#sound-timeline-duration').press('Tab')
        m=p.locator('[data-marker]');m.locator('[data-cue=event]').select_option('attack');m.locator(':scope > .character-grid [data-cue=group]').select_option(SWORD)
        self.assertEqual(p.locator('#sound-timeline-preview-weapon').count(),0)
        m.locator('[data-override-panel] summary').click();dagger=m.locator('[data-weapon=dagger]');dagger.locator('[data-cue=group]').select_option(DAGGER)
        self.assertTrue(m.locator('[data-weapon=sword] [data-cue=gain]').is_disabled())
        self.assertTrue(m.locator('[data-weapon=sword] [data-cue=variant]').is_disabled())
        dagger.locator('[data-cue=gain]').fill('.5');dagger.locator('[data-cue=gain]').press('Tab')
        p.locator('#sound-timeline-save').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
        self.assertEqual(self.b.f.timeline.load()['clips'][KEY]['markers'][0]['weaponOverrides']['dagger']['gain'],.5)
        p.locator('#sound-timeline-refresh').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Ready')")
        self.assertEqual(dagger.locator('[data-cue=group]').input_value(),DAGGER)
        panel=m.locator('[data-override-panel]')
        self.assertTrue(panel.evaluate('(e)=>e.open'))
        p.set_viewport_size({'width':1400,'height':1000})
        boxes=dagger.evaluate('(e)=>Array.from(e.children,x=>({top:x.getBoundingClientRect().top,bottom:x.getBoundingClientRect().bottom,left:x.getBoundingClientRect().left,right:x.getBoundingClientRect().right}))')
        self.assertEqual(len(boxes),5)
        self.assertLess(max(b['top'] for b in boxes),min(b['bottom'] for b in boxes))
        self.assertTrue(all(a['right']<=b['left'] for a,b in zip(boxes,boxes[1:])))
        p.evaluate('window.game1SoundsPreview=async id=>{window.lastPreview=id}')
        dagger.locator('[data-audition]').click();p.wait_for_function('window.lastPreview!=null')
        self.assertEqual(p.evaluate('window.lastPreview'),next(r['id'] for r in self.b.f.catalog.snapshot(self.b.f.config)['items'] if r['group']==DAGGER))
        m.locator('[data-weapon=sword] [data-audition]').click();p.wait_for_function(f"window.lastPreview==={next(r['id'] for r in self.b.f.catalog.snapshot(self.b.f.config)['items'] if r['group']==SWORD)}")
        panel.locator('summary').click();self.assertFalse(panel.evaluate('(e)=>e.open'))
        p.locator('#sound-timeline-save').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
        self.assertFalse(panel.evaluate('(e)=>e.open'))
        p.locator('#sound-timeline-refresh').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Ready')")
        self.assertFalse(panel.evaluate('(e)=>e.open'))
        panel.locator('summary').click()
        dagger.locator('[data-cue=group]').select_option('');p.locator('#sound-timeline-save').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
        self.assertNotIn('weaponOverrides',self.b.f.timeline.load()['clips'][KEY]['markers'][0]);self.assertEqual(m.locator(':scope > .character-grid [data-cue=group]').input_value(),SWORD)
        p.locator('#sound-timeline-clip').select_option('character__human_male|human_common__run');p.locator('#sound-timeline-add').click()
        self.assertEqual(p.locator('[data-override-panel]').count(),0)
