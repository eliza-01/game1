"""M310 presentation contract: bow reuses the hands camera and facing mechanics.

These are static integration tests; camera feel and transformed Bone poses must
still be verified in a Studio client Play session.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]

def src(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")

class HandsBowCameraParity(unittest.TestCase):
    def test_one_camera_controller_handles_rmb_for_all_weapons(self):
        camera = src("src/client/character/CameraController.luau")
        movement = src("src/client/character/MovementController.luau")
        self.assertIn("UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition", camera)
        self.assertIn("CharacterConfig.InputBindings.CameraOrbit[1]", camera)
        self.assertIn("UserInputService:GetMouseDelta()", camera)
        self.assertIn('"game1CustomCamera"', camera)
        self.assertNotIn("bowEquipped", movement)
        self.assertNotIn('GetAttribute("AnimationWeaponSet")', movement)
        self.assertIn("controllerManager.FacingDirection = if backwardActive then -moveDirection.Unit else moveDirection", movement)
        self.assertIn("moveDirection = cameraRelativeDirection(axis)", movement)
        self.assertNotIn("backwardCameraSteering", movement)

    def test_melee_facing_is_preserved_bow_capture_is_isolated(self):
        attack = src("src/client/combat/AttackController.luau")
        movement = src("src/client/character/MovementController.luau")
        self.assertIn("elseif not isBow and movementController then", attack)
        self.assertIn("movementController.MeleeMaxResidualYaw()", attack)
        self.assertIn("movementController.BeginAimFacingCompensation(", attack)
        self.assertIn("movementController.UpdateAimFacingCompensation(direction.Unit)", attack)
        self.assertIn('if root and root:IsA("BasePart") then', attack)
        self.assertIn('aimPoseController.BeginAttack(presentationTarget, attackDuration)', attack)
        self.assertIn('initialAimOrigin + initialAimDirection.Unit * AttackConfig.MaxAimDistance', attack)
        self.assertIn("function MovementController.EndAimFacingCompensation()", movement)
        self.assertIn("clearAimFacingCompensation()", movement)
        self.assertIn("aimFacingActive and not aimFacingLive and aimFacingTargetDirection", movement)

    def test_bow_torso_aim_only_while_attacking(self):
        pose = src("src/client/combat/AimPoseController.luau")
        self.assertIn('local target = if now <= activeUntil then targetPosition else nil', pose)
        self.assertNotIn('local bowAttack =', pose)
        self.assertNotIn('target = currentRoot.Position + aimDirection * 100', pose)
        self.assertIn("AfterAnimation(dt)", src("src/client/character/animation/PlayerPosePipeline.luau"))
        self.assertIn("if not target then return 0, 0, false end", pose)
        self.assertIn("pitchRotation * yawRotation * animatedRotation", pose)

    def test_bow_release_melee_timeline_and_server_remain_independent(self):
        attack = src("src/client/combat/AttackController.luau")
        self.assertIn("CharacterAttackHitEnd.Resolve(action.timeline)", attack)
        self.assertIn("BowProjectileConfig.ReleaseEvent", attack)
        self.assertNotIn("BowProjectileConfig.CaptureLeadSeconds", attack)
        self.assertIn("action.startedAt + damagePoseStart", attack)
        self.assertNotIn("bowAimAccumulator", attack)
        self.assertIn("bowAimRemote:FireServer({", attack)
        self.assertIn("meleeAimRemote:FireServer({", attack)
        self.assertIn("movementController.EndAimFacingCompensation()", attack)

if __name__ == "__main__":
    unittest.main()
