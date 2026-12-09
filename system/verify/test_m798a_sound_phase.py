"""M798a: source-phase footsteps and bounded late audio."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class SoundPhaseM798a(unittest.TestCase):
    def test_actual_sampler_and_pool(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua, str(ROOT / 'system/verify/sound_phase_m798a.lua')], cwd=ROOT, check=True, timeout=15)

    def test_no_second_clock_or_audio_instances(self):
        sampler = (ROOT / 'src/client/audio/TrackCueSampler.luau').read_text(encoding='utf-8')
        pool = (ROOT / 'src/client/audio/SpatialSoundPool.luau').read_text(encoding='utf-8')
        self.assertIn('track.TimePosition / track.Length', sampler)
        self.assertIn('speed / track.Length', sampler)
        self.assertNotIn('travel + .15', sampler)
        self.assertNotIn('Heartbeat', sampler)
        self.assertEqual(pool.count('Instance.new("Sound")'), 1)
        self.assertIn('oneShot=24, loop=6, music=2', pool)
        self.assertIn('footstep and not sound.IsLoaded', pool)
