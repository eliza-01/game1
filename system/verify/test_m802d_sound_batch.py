"""One group per atomic batch; exercise actual catalog, API and browser."""
import base64
import shutil
import unittest
from unittest.mock import patch

import test_m795_sound_sections as browser
import test_m748_sound_timelines as fixture
from test_m747_sound_catalog import wav
from api import sounds


def item(filename, value=1, **extra):
    return dict(sourceFilename=filename,wav=base64.b64encode(wav(value=value)).decode(),**extra)


class SoundBatch(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.store=self.f.catalog
        self.deps=dict(sounds=self.store,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)

    def register(self, files, **shared):
        return sounds.write('/api/sounds/register',lambda:dict(dict(name='boots',event='step',files=files),**shared),self.deps)

    def test_group_variants_and_single_export(self):
        with patch.object(self.f.timeline,'export',wraps=self.f.timeline.export) as export:
            status,result=self.register([item('boots_step_03.wav',3),item('boots_step_01.wav'),item('boots_step_07.wav',7)],events=['land'])
            self.assertEqual(status,200,result);export.assert_called_once()
        rows=self.store.snapshot(self.f.config)['items']
        self.assertEqual([r['variant'] for r in rows],[1,3,7]);self.assertEqual({r['state'] for r in rows},{'registered'})
        self.assertTrue(all(r['events']==['land','step'] for r in rows))
        status,result=self.register([item('guardian_01_step_01.wav'),item('guardian_01_step_03.wav')],name='',owner='guardian_01')
        self.assertEqual(status,200,result)
        self.assertEqual({self.store.row(r['id'])['owner'] for r in result['items']},{'guardian_01'})

    def test_invalid_batch_is_atomic(self):
        for files in ([item('boots_step_01.wav'),item('boots_hit_02.wav')],
                      [item('boots_step_01.wav'),item('other_step_02.wav')],
                      [item('boots_step_01.wav'),item('boots_step_001.wav')],
                      [item('boots_step_01.wav'),item('boots_step_00.wav')],
                      [item('boots_step_01.wav'),item('boots_step_2.wav')],
                      [item('boots_step_01.wav'),dict(item('boots_step_02.wav'),wav='bad')]):
            with self.subTest(files=[f['sourceFilename'] for f in files]):
                self.assertEqual(self.register(files)[0],400)
                self.assertEqual(self.store.snapshot(self.f.config)['items'],[])
                self.assertEqual(list(self.store.content.glob('*.wav')),[])
        existing=self.f.register(name='boots',variant=2,approve=False)
        before=self.store.row(existing['id']);paths=set(self.store.content.glob('*.wav'))
        status,result=self.register([item('boots_step_01.wav',8),item('boots_step_02.wav',9)])
        self.assertEqual(status,400,result);self.assertEqual(self.store.row(existing['id']),before)
        self.assertEqual(len(self.store.snapshot(self.f.config)['items']),1)
        self.assertEqual(set(self.store.content.glob('*.wav')),paths)

    def test_replacement_retains_approved_and_cas(self):
        old=self.f.register(name='boots',variant=1,approve=True)
        before=self.store.row(old['id']);self.f.save(self.f.marker(group=':boots:step',variant=old['filename']))
        self.store.save(dict(id=old['id'],events=['land'],profile={'volume':.25}))
        before=self.store.row(old['id']);confirm=dict(id=old['id'],sha=before['sha'])
        files=[item('boots_step_01.wav',9,replace=confirm),item('boots_step_02.wav',10)]
        self.assertEqual(self.register(files)[0],200)
        after=self.store.row(old['id']);self.assertEqual({k:v for k,v in after.items() if k!='sha'},{k:v for k,v in before.items() if k!='sha'})
        self.assertNotEqual(after['sha'],before['sha'])
        self.assertEqual(self.f.runtime()[self.f.owner]['clips']['100']['markers'][0]['variants'][0]['assetId'],'900')
        self.assertEqual(self.register(files)[0],400)
        self.store._set(after['sha'],'user:10',state='pending',operation='operations/test')
        blocked=[item('boots_step_03.wav',12),item('boots_step_01.wav',11,replace=dict(id=old['id'],sha=after['sha']))]
        self.assertEqual(self.register(blocked)[0],400)
        self.assertEqual(len(self.store.snapshot(self.f.config)['items']),2)

    def test_total_size_limit(self):
        with patch('services.sound_catalog.MAX_BYTES',len(wav())*2-1):
            self.assertEqual(self.register([item('boots_step_01.wav'),item('boots_step_02.wav')])[0],400)
        self.assertEqual(self.store.snapshot(self.f.config)['items'],[])


@unittest.skipUnless(browser.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class BatchBrowser(unittest.TestCase):
    def test_multi_select_validation_and_replacement(self):
        b=browser.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups)
        p=b.page;field=p.locator('#sounds-file');submit=p.locator('#sounds-submit')
        def upload(*names):
            field.set_input_files([dict(name=n,mimeType='audio/wav',buffer=wav(value=12+i)) for i,n in enumerate(names)])
        upload('heavy_step_01.wav','other_step_02.wav')
        self.assertTrue(submit.is_disabled());self.assertIn('one sound group',p.locator('#sounds-register-feedback').inner_text())
        upload('heavy_step_01.wav','heavy_step_001.wav')
        self.assertTrue(submit.is_disabled());self.assertIn('Duplicate',p.locator('#sounds-register-feedback').inner_text())
        upload('heavy_step_03.wav','heavy_step_01.wav')
        self.assertEqual(p.locator('#sounds-event').input_value(),'step');self.assertTrue(p.locator('#sounds-variant').is_disabled())
        self.assertEqual(submit.inner_text(),'Register / Replace 2 WAVs…')
        before=b.calls.count(('POST','/api/sounds/register'))
        p.once('dialog',lambda dialog:dialog.dismiss());submit.click()
        self.assertEqual(b.calls.count(('POST','/api/sounds/register')),before)
        p.once('dialog',lambda dialog:dialog.accept());submit.click()
        p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Registered batch') && !document.querySelector('#sounds-submit').disabled")
        self.assertEqual(b.calls.count(('POST','/api/sounds/register')),before+1)
        self.assertIn('1 new · 1 replaced',p.locator('#sounds-register-feedback').inner_text())
        self.assertFalse(p.locator('#sounds-variant').is_disabled())
        upload('splash_swim_01.wav');self.assertEqual(p.locator('#sounds-event').input_value(),'swim')
        self.assertEqual(submit.inner_text(),'Register');self.assertEqual(b.errors,[])

    def test_drop_and_unique(self):
        b=browser.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups)
        p=b.page;p.locator('#sounds-owner').select_option('guardian_01')
        raw=list(wav(value=14))
        p.evaluate('''raw=>{const dt=new DataTransfer();for(const n of [1,2])dt.items.add(new File([new Uint8Array(raw)],`guardian_01_roar_death_0${n}.wav`,{type:'audio/wav'}));document.querySelector('#sounds-drop').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true,cancelable:true}));}''',raw)
        self.assertEqual(p.locator('#sounds-name').input_value(),'roar');self.assertEqual(p.locator('#sounds-event').input_value(),'death')
        p.locator('#sounds-submit').click();p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Registered batch')")
        rows=[r for r in b.f.catalog.snapshot(b.f.config)['items'] if r['event']=='death'];self.assertEqual(len(rows),2);self.assertEqual({r['owner'] for r in rows},{'guardian_01'})
        self.assertEqual(b.errors,[])
