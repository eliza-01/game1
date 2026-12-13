"""M796: authored mixer, UI transport and actual client module tests."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import unittest
from urllib.parse import urlparse

import test_m795_sound_sections as workspace
from api import sounds
from services.sound_mixer import SoundMixer, DEFAULTS, MANIFEST, RUNTIME, compiled

ROOT = Path(__file__).resolve().parents[2]


class SoundEngineTests(unittest.TestCase):
    def test_api_round_trip_preserves_cues_and_rejects_stale_revision(self):
        fixture = workspace.fixture.SoundTimelineTest(); fixture.setUp(); self.addCleanup(fixture.doCleanups)
        fixture.register()
        deps = dict(sounds=fixture.catalog, sound_timelines=fixture.timeline, publication_config=lambda:fixture.config)
        before = fixture.catalog.snapshot(fixture.config)
        path = '/api/sounds/mixer'
        code, old = sounds.read(urlparse(path),deps)
        self.assertEqual(code,200); self.assertEqual(old['gains'],DEFAULTS)
        gains = dict(old['gains'], Master=.65, Combat=.3, Ambience=0)
        code, saved = sounds.write(path,lambda:dict(gains=gains,revision=old['revision']),deps)
        self.assertEqual(code,200); self.assertNotEqual(saved['revision'],old['revision'])
        self.assertEqual(saved['gains'],gains)
        self.assertEqual(sounds.read(urlparse(path),deps),(200,saved))
        self.assertEqual((fixture.root / RUNTIME).read_text(),compiled(gains))
        self.assertEqual(json.loads((fixture.root / MANIFEST).read_text())['gains'],gains)
        for bad in (dict(gains,Music=-1),dict(gains,Music=True),dict(gains,Music=float('nan')),dict(gains,extra=1),{'Master':1}):
            self.assertEqual(sounds.write(path,lambda:dict(gains=bad,revision=saved['revision']),deps)[0],400)
        self.assertEqual(sounds.write(path,lambda:dict(gains=DEFAULTS,revision=old['revision']),deps)[0],400)
        self.assertEqual(sounds.read(urlparse(path),deps),(200,saved))
        self.assertEqual(fixture.catalog.snapshot(fixture.config),before)

    def test_export_and_invalid_manifest(self):
        with tempfile.TemporaryDirectory() as root:
            mixer=SoundMixer(root,threading.RLock())
            mixer.export(); path=Path(root)/RUNTIME
            self.assertEqual(path.read_text(),compiled(DEFAULTS))
            p=Path(root)/MANIFEST; p.parent.mkdir(parents=True,exist_ok=True);p.write_text('{}')
            with self.assertRaises(ValueError): mixer.export()
            self.assertEqual(path.read_text(),compiled(DEFAULTS))

    def test_actual_lua_modules(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/sound_engine_m796.lua')],cwd=ROOT,check=True,timeout=15)

    def test_client_consumers_use_one_engine(self):
        base=ROOT/'src/client'; engine=(base/'audio/SoundEngine.luau').read_text(); monster=(base/'audio/MonsterSoundController.luau').read_text(); wind=(base/'world/LandscapeSwayController.luau').read_text()
        self.assertIn('Engine.Subscribe',monster);self.assertNotIn('Heartbeat:Connect',monster)
        self.assertIn('Engine.PlaySpatial',monster);self.assertIn('EnvironmentSound.PlayEvent',wind); self.assertIn('Engine.PlayLocal',(base/'audio/EnvironmentSoundController.luau').read_text())
        self.assertEqual(engine.count('Heartbeat:Connect'),1)
        makers=[p.relative_to(base).as_posix() for p in base.rglob('*.luau') if 'Instance.new("Sound")' in p.read_text(encoding='utf-8')]
        self.assertEqual(sorted(makers),['audio/SoundContentPreloader.luau','audio/SpatialSoundPool.luau'])
        preloader=(base/'audio/SoundContentPreloader.luau').read_text()
        self.assertEqual(preloader.count('Instance.new("Sound")'),1)
        self.assertIn('probe:Destroy()',preloader)
        self.assertNotIn('probe.Parent',preloader)
        self.assertNotIn('Heartbeat',preloader)
        self.assertEqual((ROOT/RUNTIME).read_text(),compiled(SoundMixer(ROOT,threading.RLock()).load()))


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class MixerBrowser(unittest.TestCase):
    # Reuse the real M795 browser fixture, not a second fake API implementation.
    def setUp(self):
        self.f=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');self.f.setUp();self.addCleanup(self.f.doCleanups);self.page=self.f.page
    def tearDown(self): self.assertEqual(self.f.errors,[])
    def test_save_reload_and_binding_draft(self):
        p=self.page;self.f.go('animations');p.locator('#sound-timeline-add').wait_for();p.locator('#sound-timeline-clip').select_option(self.f.f.key);p.locator('#sound-timeline-add').click();p.locator('[data-marker] [data-time]').fill('35');p.locator('[data-marker] [data-time]').press('Tab')
        self.f.go('mixer');p.locator('[data-channel=Master]').wait_for()
        self.assertTrue(p.locator('#sound-timeline-panel').is_hidden()); self.assertTrue(p.locator('#sounds-workspace').is_hidden())
        self.assertEqual(p.locator('[data-channel]').count(),len(DEFAULTS))
        p.locator('[data-channel=Master]').fill('65');p.locator('[data-channel=Combat]').fill('30');p.locator('[data-channel=Event_step]').fill('20');p.locator('[data-channel=Event_hit]').fill('80');p.locator('#sounds-mixer-save').click()
        p.wait_for_function("document.querySelector('#sounds-mixer-status').textContent.startsWith('Saved')")
        saved=SoundMixer(self.f.f.root,self.f.f.catalog.lock).snapshot()['gains']
        self.assertEqual((saved['Master'],saved['Event_step'],saved['Event_hit']),(.65,.2,.8))
        self.f.go('animations');self.assertEqual(p.locator('[data-marker] [data-time]').input_value(),'35')
        self.f.go('mixer');self.assertEqual(p.locator('[data-channel=Combat]').input_value(),'30')
        p.locator('#sounds-mixer-reset').click();self.assertEqual(p.locator('[data-channel=Master]').input_value(),'100')
        p.once('dialog',lambda dialog:dialog.accept());p.locator('#sounds-mixer-refresh').click();p.wait_for_function("document.querySelector('#sounds-mixer-status').textContent==='Ready'")
        self.assertEqual(p.locator('[data-channel=Master]').input_value(),'65')
        self.assertFalse(any(path.endswith('/publish') for _,path in self.f.calls))

if __name__=='__main__':unittest.main()
