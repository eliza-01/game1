"""M800 catalog/API, UI, actual Lua point pool and authority contracts."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
from urllib.parse import urlparse

import test_m795_sound_sections as workspace
from api import sounds
from services.sound_environment import SoundEnvironment, RUNTIME

ROOT=Path(__file__).resolve().parents[2]
PATH='/api/sounds/environment'


class CombatAudioTest(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.body=self.f.register(name='flesh',event='hit',value=1)
        self.f.register(name='flesh',event='hit',value=2,approve=False)
        self.f.register(name='wood',event='hit',value=3)
        self.f.register(name='arrow',event='hit',value=4)
        self.f.register(name='private',event='hit',owner='guardian_01',value=5)
        self.f.register(name='step',event='step',value=6)
        self.f.register(name='cold',event='hit',value=7,approve=False)
    def read(self):
        code,result=sounds.read(urlparse(PATH),self.deps);self.assertEqual(code,200,result);return result
    def write(self,profile,mode='combat',revision=None):
        return sounds.write(PATH,lambda:dict(mode=mode,profile=profile,revision=revision or self.read()['revision']),self.deps)
    def runtime(self):
        return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_roundtrip_dedup_approval_reassign_and_no_step_changes(self):
        self.assertEqual(self.write({'terrain':{'grass':':step:step'}},'materials')[0],200)
        rev=self.read()['revision'];before=self.env.load()['materials'];self.f.save(self.f.marker(group=':step:step'));timeline=self.f.timeline.path.read_bytes()
        p={'slash':{'actor':':flesh:hit','assets':{'wood':':wood:hit'},'terrain':{'stone':':wood:hit','snow':':cold:hit'}},'pierce':{'actor':':arrow:hit','assets':{'wood':':wood:hit'}}}
        code,result=self.write(p,revision=rev);self.assertEqual(code,200,result);self.assertEqual(result['combat'],{'slash':{'actor':':flesh:hit','surface':{'stone':':wood:hit','wood':':wood:hit','snow':':cold:hit'}},'pierce':{'actor':':arrow:hit','surface':{'wood':':wood:hit'}}})
        self.assertEqual(self.write({},revision=rev)[0],400)
        rt=self.runtime();self.assertEqual(rt['combat']['slash']['actor'],'hit|:flesh:hit');self.assertEqual(rt['combat']['pierce']['actor'],'hit|:arrow:hit')
        self.assertEqual(rt['combat']['slash']['surface']['stone'],rt['combat']['pierce']['surface']['wood']);self.assertNotIn('snow',rt['combat']['slash']['surface'])
        self.assertEqual([x['assetId'] for x in rt['cues']['hit|:flesh:hit']['variants']],['901']);self.assertEqual(rt['cues']['hit|:flesh:hit']['event'],'hit')
        self.assertEqual(self.env.load()['materials'],before);self.assertEqual(self.f.timeline.path.read_bytes(),timeline)
        code,_=sounds.write('/api/sounds/reassign',lambda:dict(id=self.body['id'],owner='',name='new'),self.deps);self.assertEqual(code,400)
        code,_=sounds.write('/api/sounds/save',lambda:dict(id=self.body['id'],events=[],profile={'volume':.25}),self.deps);self.assertEqual(code,200)
        self.assertEqual(self.runtime()['cues']['hit|:flesh:hit']['variants'][0]['volume'],.25)
        self.f.config['creatorId']='99';self.env.export();self.assertNotIn('combat',self.runtime())
        self.f.config['creatorId']='10';self.env.export();self.assertIn('combat',self.runtime())
        self.assertEqual(self.write({})[0],200);self.assertNotIn('combat',self.runtime());self.assertEqual(self.env.load()['materials'],before)
    def test_invalid_profiles_atomic(self):
        self.assertEqual(self.write({'slash':{'actor':':flesh:hit'}})[0],200);before=self.env.load();runtime=self.runtime()
        for p in (None,{'other':{}},{'slash':{'actor':':step:step'}},{'pierce':{'actor':'guardian_01:private:hit'}},{'slash':{'assets':{'lava':':wood:hit'}}},{'pierce':{'actor':1}},{'pierce':{'other':{}}}):
            self.assertEqual(self.write(p)[0],400,p);self.assertEqual(self.env.load(),before);self.assertEqual(self.runtime(),runtime)
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/combat_contact_m800.lua')],cwd=ROOT,check=True,timeout=15)
    def test_authority_wiring_and_no_second_scheduler(self):
        def read(p):return (ROOT/'src'/p).read_text()
        melee=read('server/combat/AttackService.luau');damage=read('server/combat/AttackDamageResolver.luau');npc=read('server/actor/ActorAttackExecutor.luau');bow=read('server/combat/BowHitscanService.luau');visual=read('client/combat/BowShotVisualController.luau')
        self.assertIn('collectAudio and hitCount == 0',melee);self.assertIn('if not bounceEligible then',melee)
        self.assertEqual(melee.count('ContactAudio.World(contact,'),1);self.assertLess(melee.index('AttackSessionStore.BlockForBounce'),melee.index('ContactAudio.World(contact,'))
        self.assertIn('if accepted then ContactAudio.Actor(hitPosition, query.weaponType) end',damage);self.assertIn('if accepted and root then ContactAudio.Actor(root.Position, weaponType) end',npc)
        self.assertIn('if accepted then\n            payload.contactAudio = ContactCues.Actor("pierce")',bow)
        self.assertIn('if not allowed and blocker then\n        payload.contactAudio',bow);self.assertIn('allowed and withinRange and snapshot.worldHit and not target',bow)
        self.assertIn('if t >= 1 and not entry.predicted then',visual);self.assertEqual(visual.count('ContactSound.Play('),1)
        self.assertLess(visual.index('ContactSound.Play(entry.contactAudio'),visual.index('if not part or not part:IsA("BasePart")'))
        self.assertNotIn('Raycast',read('server/audio/CombatContactEvents.luau'));self.assertNotIn('Heartbeat',read('client/audio/CombatContactSound.luau'))
        self.assertNotIn('OnServerEvent',read('server/audio/CombatContactEvents.luau'))
        self.assertIn('oneShot=24, loop=6, music=2',read('client/audio/SpatialSoundPool.luau'))


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class CombatAudioBrowser(unittest.TestCase):
    def setUp(self):
        self.b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups);self.page=self.b.page
        self.b.f.register(name='wood',event='hit',value=7)
        self.b.f.register(name='private',event='hit',owner='guardian_01',value=8)
        self.b.f.register(name='wood_blunt',event='hit',value=9)
        self.b.f.register(name='wood_slash',event='hit',value=10)
    def tearDown(self):self.assertEqual(self.b.errors,[])
    def test_canonical_filename_and_suggestion_from_library(self):
        p=self.page
        p.locator('#sounds-file').set_input_files({'name':'wood_pierce_hit_01.wav','mimeType':'audio/wav','buffer':workspace.wav(value=11)})
        self.assertEqual(p.locator('#sounds-name').input_value(),'wood_pierce')
        self.assertEqual(p.locator('#sounds-event').input_value(),'hit')
        self.assertEqual(p.locator('#sounds-filename').inner_text(),'wood_pierce_hit_01.wav')
        p.locator('#sounds-submit').click();p.wait_for_function("document.querySelector('#sounds-register-feedback').textContent.startsWith('Registered')")
        self.b.go('environment-combat')
        p.locator('[data-impact-suggest]').click()
        self.assertEqual(p.locator('[data-env-field="pierce:surface:wood"]').input_value(),':wood_pierce:hit')
        self.assertIn('0 approved',p.locator('[data-env-field="pierce:surface:wood"] option:checked').inner_text())

    def test_impact_matrix_drafts_suggestions_and_saved_bindings(self):
        p=self.page;self.b.go('environment-combat')
        actor=p.locator('[data-env-field="slash:actor:"]');actor.wait_for()
        self.assertEqual(actor.locator('option[value=":heavy:step"]').count(),0);self.assertEqual(actor.locator('option[value="guardian_01:private:hit"]').count(),0)
        actor.select_option(':heavy:hit');p.locator('[data-env-field="slash:surface:wood"]').select_option(':wood:hit')
        p.locator('[data-env-field="pierce:surface:stone"]').select_option(':heavy:hit')
        self.b.go('library');self.b.go('environment-combat');p.locator('[data-env-field="pierce:surface:stone"]').wait_for();self.assertEqual(p.locator('[data-env-field="pierce:surface:stone"]').input_value(),':heavy:hit')
        self.assertEqual(actor.input_value(),':heavy:hit')
        p.locator('[data-impact-suggest]').click();self.assertEqual(p.locator('[data-env-field="blunt:surface:wood"]').input_value(),':wood_blunt:hit');self.assertEqual(p.locator('[data-env-field="slash:surface:wood"]').input_value(),':wood:hit')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        env=SoundEnvironment(self.b.f.root,self.b.f.catalog,lambda:self.b.f.config)
        self.assertEqual(env.load()['combat'],{'slash':{'actor':':heavy:hit','surface':{'wood':':wood:hit'}},'blunt':{'surface':{'wood':':wood_blunt:hit'}},'pierce':{'surface':{'stone':':heavy:hit'}}})
        self.assertFalse(any(path.endswith('/publish') for _,path in self.b.calls))
