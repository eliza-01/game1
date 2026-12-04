import base64
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.sound_catalog import SoundCatalog, EVENTS, profile
from test_m747_sound_catalog import Animations, wav


class SoundAttenuationTest(unittest.TestCase):
    def test_neutral_defaults(self):
        for event in EVENTS:
            self.assertEqual(profile({}, event), dict(volume=1, distance=100, pitch=5))

    def test_existing_profile_preserved(self):
        with tempfile.TemporaryDirectory() as root:
            store = SoundCatalog(root, Animations())
            custom = dict(volume=.5, distance=40, pitch=3)
            item = store.register(dict(name='heavy', event='step', wav=base64.b64encode(wav()).decode(), profile=custom))
            reopened = SoundCatalog(root, Animations())
            self.assertEqual(json.loads(reopened.row(item['id'])['profile']), custom)

    def test_native_pool_configuration(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, str(ROOT / 'system/verify/sound_pool_m751.lua')], cwd=ROOT, check=True, timeout=15)


if __name__ == '__main__':
    unittest.main()
