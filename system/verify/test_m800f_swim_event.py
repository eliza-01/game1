"""M800f: register, bind, publish/export and preview swim with real stores/UI."""
import shutil
import unittest
import test_m795_sound_sections as browser
import test_m798_actor_sound as actors
from services.sound_environment import EVENTS as ENV_EVENTS
from api import sounds


def add_swim(f):
    p, _ = actors.add_subjects(f)
    original = p.snapshot
    swim = actors.clip('human_female__base__swim_move__01', 401, 'swim_move', scope='base')
    swim['looped'] = True
    def snapshot(ident):
        rows = original(ident)
        if ident == 'human_female': rows['items'].append(swim)
        return rows
    p.snapshot = snapshot
    return 'character__human_female|' + swim['clip_id']


class SwimContract(unittest.TestCase):
    def test_registration_binding_and_export(self):
        f=actors.fixture.SoundTimelineTest();f.setUp();self.addCleanup(f.doCleanups)
        key=add_swim(f)
        row=f.register(event='swim',name='splash',approve=False)
        self.assertEqual(row['filename'],'splash_swim_01.wav')
        self.assertIn('swim',f.catalog.snapshot(f.config)['events'])
        self.assertIn('swim',f.timeline.snapshot()['actorTimedEvents'])
        self.assertNotIn('swim',ENV_EVENTS)
        cue=f.marker(event='swim',group=':splash:swim')
        f.timeline.save_clip(dict(key=key,duration=2,markers=[cue]))
        self.assertEqual(f.runtime(),{})
        f.catalog._set(f.catalog.row(row['id'])['sha'],'user:10',state='published',asset_id='901',moderation='Approved')
        self.assertEqual(f.timeline.export(),[])
        runtime=f.runtime()['character__human_female']['clips']['401']
        self.assertEqual(runtime['slot'],'swim_move')
        self.assertEqual(runtime['markers'][0]['event'],'swim')
        self.assertEqual(runtime['markers'][0]['variants'][0]['assetId'],'901')
        self.assertEqual(runtime['markers'][0]['time'],.2)
        def bridge(session,defs):
            self.assertEqual(defs[0]['variants'][0]['assetId'],'901')
            return {'duration':2}
        f.timeline.open(dict(key=key,duration=2,markers=[cue]),bridge)
        with self.assertRaises(ValueError): f.timeline.save_clip(dict(key=key,duration=2,markers=[dict(cue,event='waterenter')]))


@unittest.skipUnless(browser.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class SwimBrowser(unittest.TestCase):
    def test_register_and_bind_swim(self):
        b=browser.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups)
        key=add_swim(b.f);p=b.page
        p.evaluate('game1SoundsLoad()')
        p.locator('#sounds-owner option[value=character__human_female]').wait_for(state='attached')
        p.locator('#sounds-file').set_input_files({'name':'splash_swim_01.wav','mimeType':'audio/wav','buffer':browser.wav(value=12)})
        self.assertEqual(p.locator('#sounds-event').input_value(),'swim')
        self.assertEqual(p.locator('#sounds-filename').inner_text(),'splash_swim_01.wav')
        p.locator('#sounds-submit').click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Registered') && !document.querySelector('#sounds-submit').disabled")
        b.go('animations-characters');p.locator('#sounds-binding-owner').select_option('character__human_female')
        p.locator(f'#sound-timeline-clip option[value="{key}"]').wait_for(state='attached')
        p.locator('#sound-timeline-clip').select_option(key)
        p.locator('#sound-timeline-add').click()
        self.assertEqual(p.locator('[data-marker] [data-cue=event]').input_value(),'swim')
        self.assertEqual(p.locator('[data-marker] [data-cue=group]').input_value(),':splash:swim')
        p.locator('#sound-timeline-duration').fill('2');p.locator('#sound-timeline-duration').press('Tab')
        p.locator('#sound-timeline-save').click()
        p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
        self.assertEqual(b.f.timeline.load()['clips'][key]['markers'][0]['event'],'swim')
        self.assertEqual(b.errors,[])

if __name__=='__main__':unittest.main()
