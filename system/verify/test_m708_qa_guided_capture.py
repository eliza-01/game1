from pathlib import Path
import shutil
import subprocess
import unittest
ROOT=Path(__file__).resolve().parents[2]
class GuidedQA(unittest.TestCase):
    def test_panel_lifecycle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('No Lua CLI')
        subprocess.run([lua,'system/verify/runtime_acceptance_panel_m708.lua'],cwd=ROOT,check=True,timeout=15)
    def test_capture_time_source_and_no_new_profiler(self):
        panel=(ROOT/'src/client/dev/RuntimeAcceptancePanel.luau').read_text()
        capture=(ROOT/'src/client/dev/RuntimeAcceptanceCapture.luau').read_text()
        self.assertIn('return true,state.startedAt',capture)
        self.assertIn('Workspace:GetServerTimeNow()-startedAt',panel)
        self.assertNotIn('SetAttribute',panel)
        self.assertNotIn('Heartbeat',panel)
        self.assertNotIn('RenderStepped',panel)
