"""M799: real catalog/API, runtime cue projection, browser and Lua contact tests."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
from urllib.parse import urlparse

import test_m795_sound_sections as workspace
from api import sounds
from services.sound_environment import SoundEnvironment, RUNTIME
from services.sound_materials import FAMILIES
from services.location_asset_taxonomy import surface_material, MATERIAL_BY_ID

ROOT=Path(__file__).resolve().parents[2]
PATH='/api/sounds/environment'


class SurfaceSoundTest(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
        self.grass=self.f.register(name='boots_grass')
        self.wood=self.f.register(name='boots_wood',value=1)
        self.f.register(name='boots_wood',value=2,approve=False)
        self.f.register(name='private',owner='guardian_01',value=3)
        self.f.register(name='sword',event='attack',value=4)
        self.f.register(name='snow',value=5,approve=False)
        self.f.register(name='heavy',value=6)
    def read(self):
        code,result=sounds.read(urlparse(PATH),self.deps);self.assertEqual(code,200,result);return result
    def write(self,profile,revision=None):
        return sounds.write(PATH,lambda:dict(mode='materials',profile=profile,revision=revision or self.read()['revision']),self.deps)
    def runtime(self):
        return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_roundtrip_approval_dedup_gain_and_unchanged_timeline(self):
        initial=self.read();self.assertEqual(tuple(initial['materialFamilies']),FAMILIES);self.assertEqual(initial['materials'],{})
        self.assertEqual(surface_material('snow'),'snow');self.assertEqual(MATERIAL_BY_ID['snow']['soundFamily'],'snow')
        self.f.save(self.f.marker(gain=.4));before=self.f.timeline.path.read_bytes()
        marker=self.f.runtime()['guardian_01']['clips']['100']['markers'][0]
        self.assertEqual(marker['surfaceGain'],.4);self.assertEqual(marker['variants'][0]['volume'],.4)
        profile={'terrain':{'grass':':boots_grass:step','snow':':snow:step','earth':''},'assets':{'wood':':boots_wood:step','grass':':boots_grass:step'}}
        code,result=self.write(profile,initial['revision']);self.assertEqual(code,200,result)
        self.assertEqual(self.write(profile,initial['revision'])[0],400)
        self.assertEqual(self.f.timeline.path.read_bytes(),before)
        rt=self.runtime();self.assertEqual(len(rt['cues']),2);self.assertNotIn('snow',rt['materials']['surface'])
        self.assertEqual(rt['materials']['surface']['grass'],'step|:boots_grass:step');self.assertEqual(set(rt['materials']),{'surface'})
        wood=rt['cues'][rt['materials']['surface']['wood']];self.assertEqual(wood['event'],'step');self.assertEqual([v['assetId'] for v in wood['variants']],['901'])
        self.assertTrue(any('snow run' in w for w in result['warnings']))
        self.assertNotIn('earth',result['materials']['surface'])
        code,_=sounds.write('/api/sounds/save',lambda:dict(id=self.wood['id'],events=[],profile={'volume':.25}),self.deps);self.assertEqual(code,200)
        self.assertEqual(self.runtime()['cues']['step|:boots_wood:step']['variants'][0]['volume'],.25)
        code,_=sounds.write('/api/sounds/reassign',lambda:dict(id=self.wood['id'],owner='',name='other'),self.deps);self.assertEqual(code,400)
        self.f.config['creatorId']='99';self.env.export();self.assertNotIn('materials',self.runtime());self.assertEqual(self.runtime()['cues'],{})
        self.f.config['creatorId']='10';self.env.export();self.assertIn('materials',self.runtime())
        self.assertEqual(self.write({})[0],200);self.assertNotIn('materials',self.runtime());self.assertNotIn('materials',self.env.load())
    def test_validation_preserves_existing_event_and_material_profile(self):
        self.f.register(name='gust',event='wind',value=7)
        code,_=sounds.write(PATH,lambda:dict(mode='events',profile={'wind':':gust:wind','dawn':'','nightfall':'','waterenter':'','waterexit':''},revision=self.read()['revision']),self.deps);self.assertEqual(code,200)
        self.assertEqual(self.write({'terrain':{'grass':':boots_grass:step'}})[0],200)
        before=self.env.load();runtime=self.runtime()
        for bad in ({'terrain':{'lava':':boots_grass:step'}},{'water':{'grass':':boots_grass:step'}},{'assets':{'wood':'guardian_01:private:step'}},{'assets':{'wood':':sword:attack'}},{'assets':{'wood':123}}, {'assets':[]},None):
            self.assertEqual(self.write(bad)[0],400,bad)
        self.assertEqual(self.env.load(),before);self.assertEqual(self.runtime(),runtime)
        self.assertEqual(runtime['events']['wind'],'wind|:gust:wind')
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/surface_sound_m799.lua')],cwd=ROOT,check=True,timeout=15)


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class SurfaceSoundBrowser(unittest.TestCase):
    def setUp(self):
        self.b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups);self.page=self.b.page
        self.b.f.register(name='boots_wood',value=8)
    def tearDown(self): self.assertEqual(self.b.errors,[])
    def test_unified_bank_draft_and_roundtrip(self):
        p=self.page;self.b.go('environment-materials')
        p.locator('[data-env-field="surface:grass"]').wait_for()
        self.assertEqual(p.locator('.sound-material-bank select').count(),7)
        self.assertIn('All surfaces',p.locator('.sound-material-bank').nth(0).inner_text())
        terrain=p.locator('[data-env-field="surface:grass"]');asset=p.locator('[data-env-field="surface:wood"]')
        self.assertEqual(terrain.locator('option[value=":heavy:hit"]').count(),0)
        self.assertEqual(terrain.locator('option[value="guardian_01:heavy:step"]').count(),0)
        terrain.select_option(':heavy:step');asset.select_option(':boots_wood:step')
        self.b.go('library');self.b.go('environment-materials')
        self.assertEqual(terrain.input_value(),':heavy:step');self.assertEqual(asset.input_value(),':boots_wood:step')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        env=SoundEnvironment(self.b.f.root,self.b.f.catalog,lambda:self.b.f.config)
        self.assertEqual(env.load()['materials'],{'surface':{'grass':':heavy:step','wood':':boots_wood:step'}})
        terrain.select_option('');p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertEqual(env.load()['materials'],{'surface':{'wood':':boots_wood:step'}})
        self.assertFalse(any(path.endswith('/publish') for _,path in self.b.calls))
