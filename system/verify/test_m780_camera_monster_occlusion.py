"""M780: camera-only filter ownership and lifecycle; native scene test remains open."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
CAMERA = (ROOT / 'src/client/character/CameraController.luau').read_text(encoding='utf-8')


class CameraMonsterOcclusionM780(unittest.TestCase):
    def test_only_orbit_ray_owns_filter(self):
        refresh = CAMERA.split('local function refreshCameraCollisionFilter()', 1)[1].split('local function onCameraCollisionFolderChanged', 1)[0]
        self.assertIn('if character then table.insert(excluded, character) end', refresh)
        self.assertIn('Workspace:FindFirstChild("Monsters")', refresh)
        self.assertIn('monsters:IsA("Folder")', refresh)
        self.assertIn('table.insert(excluded, monsters)', refresh)
        self.assertIn('raycastParameters.FilterDescendantsInstances = excluded', refresh)
        self.assertEqual(CAMERA.count('raycastParameters.FilterDescendantsInstances ='), 1)
        self.assertEqual(CAMERA.count('Workspace:Raycast('), 1)
        self.assertIn('Workspace:Raycast(target, desiredPosition - target, raycastParameters)', CAMERA)
        self.assertIn('result.Position + result.Normal * CharacterConfig.CameraCollisionPadding', CAMERA)
        self.assertIn('raycastParameters.IgnoreWater = false', CAMERA)
        self.assertIn('raycastParameters.FilterType = Enum.RaycastFilterType.Exclude', CAMERA)
        self.assertNotIn('NPCs', refresh)
        self.assertNotIn('GetDescendants', refresh)
        self.assertNotIn('GetChildren', refresh)

    def test_lifecycle_not_per_frame(self):
        start = CAMERA.split('function CameraController.Start()', 1)[1]
        self.assertIn('Workspace.ChildAdded:Connect(onCameraCollisionFolderChanged)', start)
        self.assertIn('Workspace.ChildRemoved:Connect(onCameraCollisionFolderChanged)', start)
        self.assertIn('if child.Name == "Monsters" then refreshCameraCollisionFilter() end', CAMERA)
        self.assertIn('refreshCameraCollisionFilter()\n\n\tlocalPlayer.CharacterAdded', start)
        bind = CAMERA.split('local function setCharacter(', 1)[1].split('local function releaseMouse', 1)[0]
        self.assertLess(bind.index('refreshCameraCollisionFilter()'), bind.index('task.wait('))
        self.assertIn('root = nil\n            refreshCameraCollisionFilter()', start)
        orbit = CAMERA.split('local function setCameraOrbit(', 1)[1].split('local CREATION_STAGES', 1)[0]
        self.assertNotIn('refreshCameraCollisionFilter', orbit)
        self.assertEqual(CAMERA.count('RunService:BindToRenderStep('), 2)

    def test_lod_proxies_already_nonquery_and_aim_unchanged(self):
        lod = (ROOT / 'src/client/actor/MnpcLodController.luau').read_text(encoding='utf-8')
        aim = (ROOT / 'src/client/character/MobileAutoAimTargeting.luau').read_text(encoding='utf-8')
        self.assertIn('part.CanQuery = false', lod)
        self.assertIn('params.FilterDescendantsInstances = {character, candidate}', aim)
        self.assertIn('Workspace:Raycast(camera.CFrame.Position, ray, params)', aim)
        self.assertIn('camera:ViewportPointToRay', CAMERA)


if __name__ == '__main__':
    unittest.main()
