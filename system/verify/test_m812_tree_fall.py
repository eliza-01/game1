from pathlib import Path
import shutil, subprocess, unittest
ROOT=Path(__file__).resolve().parents[2]

class TreeFallTests(unittest.TestCase):
    def test_pivot_and_sink(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/tree_fall_m812.lua')],cwd=ROOT,check=True,timeout=10)
    def test_limited_animation_contract(self):
        s=(ROOT/'src/server/gathering/TreeFallPresentation.luau').read_text()
        for forbidden in ('Heartbeat','RenderStepped','RemoteEvent','Instance.new("Part")'):
            self.assertNotIn(forbidden,s)
        self.assertIn('Config.DeathIdleSinkSeconds',s)
        self.assertIn('GROUND_HOLD_SECONDS = 2',s)
        self.assertIn('task.cancel(holdTask)',s)
        self.assertIn('model:PivotTo',s)
        self.assertIn('progress:Destroy()',s)
        ui=(ROOT/'system/control-center/static/mechanics.js').read_text()
        self.assertIn('1 wide × 3 deep × 10 high',ui)
        self.assertIn('Depth gap · studs',ui)
        self.assertIn('Respawn after sink · sec',ui)
