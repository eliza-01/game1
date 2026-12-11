"""M803g: real pool and typed content preloader, without Roblox engine claims."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT=Path(__file__).resolve().parents[2]

class AudioReliability(unittest.TestCase):
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/sound_reliability_m803g.lua')],cwd=ROOT,check=True,timeout=15)

    def test_wiring_and_budgets(self):
        base=ROOT/'src/client/audio'
        engine=(base/'SoundEngine.luau').read_text()
        preloader=(base/'SoundContentPreloader.luau').read_text()
        pool=(base/'SpatialSoundPool.luau').read_text()
        self.assertEqual(engine.count('Heartbeat:Connect'),1)
        self.assertNotIn('Heartbeat',preloader)
        self.assertNotIn('RemoteEvent',preloader)
        self.assertIn('oneShot=24, loop=6, music=2',pool)
        self.assertIn('STEP_WARM_CAP = 16',pool)
        self.assertIn('MAX_QUEUED=64',preloader)
        self.assertIn('probe:Destroy()',preloader)
        self.assertNotIn('probe.Parent',preloader)
        self.assertIn('Preloader.WarmCues(cues,Engine.Priority.OwnStep)',engine)
        self.assertIn('Engine.WarmCues(cues,Engine.Priority.OwnSwitch)',(base/'WeaponSwitchSound.luau').read_text())
        self.assertIn('Engine.WarmCues(deathCues,Engine.Priority.Combat)',(base/'MonsterSoundController.luau').read_text())
