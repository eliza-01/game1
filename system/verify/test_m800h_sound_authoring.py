"""M800h: actual browser + catalog stores, presentation-only changes."""
import shutil
import unittest
import test_m795_sound_sections as workspace
from services.sound_environment import SoundEnvironment, EVENTS, RUNTIME


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'), 'Requires Chromium and Playwright')
class SoundAuthoringBrowser(unittest.TestCase):
    def setUp(self):
        self.b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration')
        self.b.setUp();self.addCleanup(self.b.doCleanups)
        self.p=self.b.page
        self.env=SoundEnvironment(self.b.f.root,self.b.f.catalog,lambda:self.b.f.config)
    def tearDown(self):
        self.assertEqual(self.b.errors,[])
    def save(self):
        self.p.locator('#sounds-environment-save').click()
        self.p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
    def go(self, page, heading):
        self.b.go(page)
        self.p.wait_for_function("heading=>document.querySelector('#sounds-environment-heading').textContent===heading && !document.querySelector('#sounds-environment-save').disabled",arg=heading)
    def test_event_categories_and_independent_save(self):
        p=self.p
        for i,event in enumerate(EVENTS):self.b.f.register(name='test',event=event,value=i+10)
        self.env.save(dict(mode='events',revision=self.env.snapshot()['revision'],profile={e:':test:'+e for e in EVENTS}))
        self.go('environment-events','Environment events')
        self.assertEqual(p.locator('.sound-event-section h4').all_text_contents(),['Weather','Time of day'])
        self.assertEqual(p.locator('[data-env-field]').evaluate_all('(rows)=>rows.map(r=>r.dataset.envField)'),['wind','dawn','nightfall'])
        self.assertEqual(p.locator('[data-env-field=wind]').input_value(),':test:wind')
        p.locator('[data-env-field=wind]').select_option('')
        self.go('gameplay-events','Gameplay events')
        self.assertEqual(p.locator('.sound-event-section h4').all_text_contents(),['Water contact','Equipment'])
        self.assertEqual(p.locator('[data-env-field]').evaluate_all('(rows)=>rows.map(r=>r.dataset.envField)'),['waterenter','waterexit']+['equipment:'+e+':'+k for k in self.env.snapshot()['equipmentTypes'] for e in self.env.snapshot()['equipmentEvents']])
        self.assertEqual(p.locator('[data-env-field=waterenter]').input_value(),':test:waterenter')
        p.locator('[data-env-field=waterexit]').select_option('')
        self.save()
        self.assertEqual(self.env.load()['events'],{e:':test:'+e for e in EVENTS if e!='waterexit'})
        self.go('environment-events','Environment events')
        self.assertEqual(p.locator('[data-env-field=wind]').input_value(),'')
        self.save()
        self.assertEqual(self.env.load()['events'],{e:':test:'+e for e in EVENTS if e not in ('waterexit','wind')})
        self.go('gameplay-events','Gameplay events')
        self.assertEqual(p.locator('[data-env-field=waterexit]').input_value(),'')
        self.assertEqual(p.locator('[data-env-field=waterenter]').input_value(),':test:waterenter')
        self.assertFalse(any(path.endswith('/publish') for _,path in self.b.calls))
    def test_search_save_reset_and_manual_close(self):
        p=self.p;self.go('environment-materials','Run · surface contact')
        editor=p.locator('.sound-material-categories');editor.locator('summary').click()
        search=p.locator('[data-category-search]');count=p.locator('[data-category-count]')
        self.assertEqual(count.inner_text(),'45 / 45')
        search.fill('LIME');self.assertEqual(count.inner_text(),'1 / 45')
        self.assertTrue(p.locator('[data-native-category=Limestone]').is_visible())
        p.locator('[data-native-category=Limestone]').select_option('ground')
        search.fill('wood');self.assertEqual(count.inner_text(),'2 / 45')
        p.locator('[data-native-category=WoodPlanks]').select_option('stone')
        search.fill('no-such-material');self.assertTrue(p.locator('[data-category-empty]').is_visible())
        before=self.b.calls[:];search.press('Enter');self.assertEqual(self.b.calls,before)
        search.fill('limestone');self.save()
        self.assertTrue(editor.evaluate('(e)=>e.open'));self.assertEqual(search.input_value(),'limestone');self.assertEqual(count.inner_text(),'1 / 45')
        self.assertEqual(self.env.load()['materialCategories'],{'terrain':{'Limestone':'ground','WoodPlanks':'stone'}})
        p.locator('[data-category-reset]').click();self.assertTrue(editor.evaluate('(e)=>e.open'))
        self.assertEqual(search.input_value(),'limestone');self.assertEqual(p.locator('[data-native-category=Limestone]').input_value(),'stone')
        self.save();self.assertNotIn('materialCategories',self.env.load())
        editor.locator('summary').click();self.save();self.assertFalse(editor.evaluate('(e)=>e.open'))
        self.go('environment-events','Environment events');self.go('environment-materials','Run · surface contact')
        self.assertFalse(editor.evaluate('(e)=>e.open'));editor.locator('summary').click();self.assertEqual(search.input_value(),'limestone')

if __name__=='__main__':unittest.main()
