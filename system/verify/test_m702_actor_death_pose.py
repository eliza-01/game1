from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]

class ActorDeathPose(unittest.TestCase):
    def test_server_publishes_exact_death_identity(self):
        for path, model in [('npc/NpcAnimationService.luau', 'entity'), ('monster/MonsterDeathLifecycle.luau', 'model')]:
            s = (ROOT / 'src/server' / path).read_text('utf-8')
            self.assertLess(s.index(f'{model}:SetAttribute("DeathAnimationAssetId"'), s.index('DeathAnimationPolicy.Start('))
            self.assertLess(s.index(f'{model}:SetAttribute("DeathAnimationTerminalTime"'), s.index(f'{model}:SetAttribute("DeathTerminalPoseHeld", true)') if model == 'entity' else s.index('enterDeathIdle(state, model, entry)', s.index('DeathAnimationTerminalTime')))
    def test_client_only_active_corpses_and_no_proxy(self):
        s = (ROOT / 'src/client/actor/ActorDeathPoseController.luau').read_text('utf-8')
        self.assertEqual(s.count('RunService.PreAnimation:Connect('), 1)
        self.assertIn('if next(active) == nil then return end', s)
        self.assertIn('for record in pairs(active)', s)
        self.assertNotIn('GetDescendants', s)
        self.assertNotIn('SetAttribute', s)
        self.assertNotIn('Instance.new("Animator")', s)
        self.assertIn('if not track and held and terminal then', s)
        self.assertIn('if record.owned and record.track then', s)
    def test_real_hold_and_observer_step_with_lua_doubles(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('standalone Lua unavailable')
        policy = (ROOT / 'src/shared/combat/DeathAnimationPolicy.luau').read_text('utf-8')
        policy = re.sub(r': (?:AnimationTrack|number)\??(?=[,)\n])', '', policy).replace(': (boolean, number?)', '')
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / 'policy.lua'; p.write_text(policy, encoding='utf-8')
            subprocess.run([lua, str(ROOT/'system/verify/actor_death_pose_m702.lua'), str(p), str(ROOT/'src/client/actor/ActorDeathPoseController.luau')], check=True, timeout=15)
