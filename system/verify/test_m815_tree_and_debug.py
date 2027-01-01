"""M815: live reticle preview and independent actor/resource contact dispatch.

Actual Lua logic runs with Roblox API doubles. No native Play or replication
claim; the owner's two-client acceptance is in the Gathering workflow.
"""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class TreeAndDebugM815(unittest.TestCase):
    def test_reticle_preview_actual_module(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua unavailable')
        subprocess.run([lua, 'system/verify/melee_debug_m815.lua'], cwd=ROOT, check=True, timeout=15)

    def test_debug_uses_same_aim_and_limits_without_gameplay_changes(self):
        sample = read('src/client/dev/MeleeDebugAim.luau')
        preview = read('src/client/dev/MeleeArcPreview.luau')
        overlay = read('src/client/dev/TestLoadoutController.luau')
        attack = read('src/server/combat/AttackService.luau')
        camera = read('src/client/character/CameraController.luau')
        aim = read('src/client/combat/AimPoseController.luau')
        self.assertIn('CameraController.GetAimRay()', sample)
        self.assertIn('return CameraController.GetAimRay()', aim)
        self.assertIn('AttackAimGeometry.Normalize(root.Position', sample)
        self.assertIn('Facing.Resolve(root.CFrame.LookVector, aimDirection)', sample)
        self.assertIn('MeleeMovingFacing.Resolve(root.CFrame.LookVector, session.attackFacingDirection)', attack)
        for field in ('Config.Range', 'Config.MaxAimDistance', 'Config.MeleeDefaultArcAngle', 'Config.MeleeVerticalPadding'):
            self.assertIn(field, sample)
            self.assertIn(field, attack)
        self.assertIn('DebugAim.Sample(character, root)', preview)
        self.assertIn('MeleeDebugAim.Sample(own, root)', overlay)
        self.assertIn('local displacement = contact - origin', overlay)
        self.assertIn('Enum.RenderPriority.Camera.Value + 1', camera)
        self.assertIn('Enum.RenderPriority.Camera.Value + 2', preview)
        self.assertIn('RunService:UnbindFromRenderStep(RENDER_KEY)', preview)
        self.assertNotIn('root.CFrame =', preview)
        self.assertNotIn('Raycast(', sample)
        self.assertNotIn('RemoteEvent', sample)

    def test_actor_and_gathering_paths_are_independent(self):
        attack = read('src/server/combat/AttackService.luau')
        apply = attack.split('local function applyMeleeArc', 1)[1].split('local function scheduleMeleeArc', 1)[0]
        self.assertLess(apply.index('AttackDamageResolver.Apply'), apply.index('GatheringService.TryHit'))
        self.assertIn('if GatheringService and not session.gatheringContact and (session.weaponType == "axe" or session.weaponType == "")', apply)
        self.assertEqual(apply.count('GatheringService.TryHit'), 1)
        self.assertIn('session.gatheringContact = true\n        return false', apply)
        self.assertIn('collectAudio and hitCount == 0', apply)
        # Gathering and actor occlusion contracts are unchanged.
        gather = read('src/server/gathering/GatheringService.luau')
        self.assertIn('MeleeTargetQuery.IsUnobstructed', gather)
        self.assertIn('node.timer = task.delay(Profile.RespawnSeconds', gather)
        self.assertIn('node.fallCancel = Fall.Begin', gather)


if __name__ == '__main__':
    unittest.main()
