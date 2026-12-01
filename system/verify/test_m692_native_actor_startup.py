"""M692: actual shared native-track lifecycle with engine doubles."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]

class NativeActorStartupTest(unittest.TestCase):
    def test_native_track_lifecycle(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_actor_lower_track_m692.lua'], cwd=ROOT, check=True, timeout=15)

    def test_shared_preload_and_fallback_contract(self):
        preload = (ROOT/'src/client/character/animation/WorldAnimationPreloader.luau').read_text()
        self.assertIn('NativeActorLowerRegistry', preload)
        self.assertIn('for nativeKey, row in pairs(NativeLower)', preload)
        self.assertIn('nativeKey:sub(1, #prefix) == prefix', preload)
        for path in ('actor/NpcAttackLocomotionController.luau', 'monster/MonsterAttackLocomotionController.luau'):
            code = (ROOT/'src/client'/path).read_text()
            self.assertIn(':FailureReason()', code)
            self.assertIn(':DescribeFailure(failure)', code)
            self.assertIn('entry.nativeRetryAt = os.clock() + 10', code)
            self.assertNotIn('nativeFailed', code)
