"""M800e unified material migration, shared water events, browser, runtime doubles."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
import test_m795_sound_sections as workspace
from api import sounds
from services.sound_environment import SoundEnvironment, MANIFEST, RUNTIME, EVENTS, encoded
from services import sound_materials

ROOT=Path(__file__).resolve().parents[2]

class SurfaceWaterTest(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.a=self.f.register(name='terrain',value=1)
        self.b=self.f.register(name='asset',value=2)
        self.c=self.f.register(name='stone',event='hit',value=3)
        self.d=self.f.register(name='wood',event='hit',value=4)
        self.enter=self.f.register(name='splash',event='waterenter',value=5)
        self.exit=self.f.register(name='splash',event='waterexit',value=6,approve=False)
        self.private=self.f.register(name='private',owner='guardian_01',event='waterenter',value=7)
    def save(self,mode,p,**kwargs):
        return self.env.save(dict(mode=mode,profile=p,revision=self.env.snapshot()['revision'],**kwargs))
    def runtime(self):return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def legacy(self):
        data={'schemaVersion':2,'zones':{},'events':{},'materials':{'terrain':{'grass':':terrain:step'},'assets':{'grass':':asset:step','wood':':asset:step'}},'combat':{'melee':{'terrain':{'stone':':stone:hit'},'assets':{'stone':':wood:hit'},'actor':':wood:hit'},'bow':{'assets':{'wood':':wood:hit'}}}}
        path=self.f.root/MANIFEST;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(encoded(data));return data
    def test_merge_non_destructive_and_reassign_protection(self):
        original=self.legacy();path=self.f.root/MANIFEST;raw=path.read_bytes()
        snap=self.env.snapshot();self.assertEqual(snap['materials'],{'surface':{'grass':':terrain:step','wood':':asset:step'}})
        self.assertEqual(snap['mergeConflicts']['materials'],{'grass':{'terrain':':terrain:step','assets':':asset:step'}})
        self.assertEqual(snap['mergeConflicts']['combat']['melee']['stone']['assets'],':wood:hit')
        self.assertTrue(any('merge review required' in w for w in self.env.export()));self.assertEqual(path.read_bytes(),raw)
        self.assertEqual(self.runtime()['materials']['surface']['grass'],'step|:terrain:step')
        # Conflicting authoring references remain protected until Save.
        for row in (self.a,self.b,self.c,self.d):
            with self.assertRaises(ValueError):self.env.assert_reassign(self.f.catalog.row(row['id']))
        with self.assertRaisesRegex(ValueError,'Confirm'):self.save('materials',snap['materials'])
        with self.assertRaisesRegex(ValueError,'Confirm'):self.save('combat',snap['combat'])
        self.assertEqual(path.read_bytes(),raw)
        selected={'surface':{'grass':':asset:step','wood':':asset:step'}}
        self.save('materials',selected,confirmMerge=True);self.assertEqual(self.env.load()['materials'],selected)
        self.assertEqual(self.env.load()['combat'],original['combat']);self.assertEqual(self.runtime()['materials'],{'surface':{'grass':'step|:asset:step','wood':'step|:asset:step'}})
        self.save('combat',snap['combat'],confirmMerge=True,confirmImpactMigration=True);self.assertEqual(self.env.snapshot()['mergeConflicts'],{'materials':{},'combat':{}})
        self.assertEqual(set(self.runtime()['combat']['slash']),{'surface','actor'})
        self.assertEqual(self.runtime()['combat']['slash']['surface']['stone'],'hit|:stone:hit')
    def test_water_common_approval_replacement_export(self):
        self.legacy();before=self.env.load();p={e:'' for e in EVENTS};p.update(waterenter=':splash:waterenter',waterexit=':splash:waterexit')
        result=self.save('events',p);rt=self.runtime();self.assertEqual(rt['events'],{'waterenter':'waterenter|:splash:waterenter'})
        self.assertEqual(rt['cues'][rt['events']['waterenter']]['event'],'waterenter');self.assertTrue(any('waterexit' in w for w in result['warnings']))
        self.assertEqual(self.env.load()['materials'],before['materials']);self.assertEqual(self.env.load()['combat'],before['combat'])
        for group in ('guardian_01:private:waterenter',':stone:hit'):
            with self.assertRaises(ValueError):self.save('events',dict(p,waterenter=group))
        self.assertEqual(self.runtime(),rt)
        code,_=sounds.write('/api/sounds/save',lambda:dict(id=self.enter['id'],events=[],profile={'volume':.2}),self.deps);self.assertEqual(code,200)
        self.assertEqual(self.runtime()['cues']['waterenter|:splash:waterenter']['variants'][0]['volume'],.2)
        with self.assertRaises(ValueError):self.env.assert_reassign(self.f.catalog.row(self.enter['id']))
        self.f.config['creatorId']='99';self.env.export();self.assertEqual(self.runtime()['events'],{})
        self.f.config['creatorId']='10';self.env.export();self.assertIn('waterenter',self.runtime()['events'])
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/water_contact_m800e.lua')],cwd=ROOT,check=True,timeout=15)
    def test_ownership_and_disabled_paths(self):
        w=(ROOT/'src/client/audio/WaterContactSound.luau').read_text();init=(ROOT/'src/client/init.client.luau').read_text()
        self.assertIn('WaterContactSound',init);self.assertEqual(w.count('Engine.Subscribe('),1)
        self.assertIn('not enter and not exit',w);self.assertIn('local MAX_REMOTE=32',w);self.assertIn('local REMOTE_INTERVAL=.25',w)
        for forbidden in ('Heartbeat:Connect','RemoteEvent','Instance.new','Raycast('):self.assertNotIn(forbidden,w)
        self.assertIn('Contact.AudioSurface(c.model,c.root)',w);self.assertIn('character:GetAttribute("Swimming")',w)
        self.assertIn('Engine.PlaySpatial(p,cue,"Characters",priority,position)',w)
        self.assertIn('Engine.WarmCues(cues,Engine.Priority.OwnWater)',w)

@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class SurfaceWaterBrowser(unittest.TestCase):
    def setUp(self):
        self.b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups);self.page=self.b.page
        self.b.f.register(name='alt',value=8);self.b.f.register(name='splash',event='waterenter',value=9);self.b.f.register(name='splash',event='waterexit',value=10)
        self.b.f.register(name='private',owner='guardian_01',event='waterenter',value=11)
    def tearDown(self):self.assertEqual(self.b.errors,[])
    def test_conflict_confirmation_and_water_bindings(self):
        p=self.page;env=SoundEnvironment(self.b.f.root,self.b.f.catalog,lambda:self.b.f.config)
        legacy={'schemaVersion':2,'zones':{},'events':{},'materials':{'terrain':{'grass':':heavy:step'},'assets':{'grass':':alt:step'}}}
        path=self.b.f.root/MANIFEST;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(encoded(legacy));raw=path.read_bytes()
        self.b.go('environment-materials');field=p.locator('[data-env-field="surface:grass"]');field.wait_for();self.assertEqual(field.input_value(),':heavy:step')
        self.assertEqual(p.locator('.sound-material-bank select').count(),7)
        self.assertIn('merge review required',p.locator('#sounds-environment-warnings').inner_text())
        field.select_option(':alt:step');p.once('dialog',lambda d:d.dismiss());p.locator('#sounds-environment-save').click();self.assertEqual(path.read_bytes(),raw)
        p.once('dialog',lambda d:d.accept());p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertEqual(env.load()['materials'],{'surface':{'grass':':alt:step'}})
        self.b.go('gameplay-events');enter=p.locator('[data-env-field=waterenter]');enter.wait_for();self.assertEqual(enter.locator('option[value="guardian_01:private:waterenter"]').count(),0)
        enter.select_option(':splash:waterenter');p.locator('[data-env-field=waterexit]').select_option(':splash:waterexit');p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertEqual(env.load()['events'],{'waterenter':':splash:waterenter','waterexit':':splash:waterexit'})
        self.b.go('library');p.locator('#sounds-file').set_input_files({'name':'river_waterenter_01.wav','mimeType':'audio/wav','buffer':workspace.wav(value=12)})
        self.assertEqual(p.locator('#sounds-event').input_value(),'waterenter');self.assertEqual(p.locator('#sounds-filename').inner_text(),'river_waterenter_01.wav')

if __name__=='__main__':unittest.main()
