"""M711 static input and lifecycle contracts; device execution remains separate."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
TOUCH = (ROOT / 'src/client/character/MobileInputController.luau').read_text(encoding='utf-8')
CAM = (ROOT / 'src/client/character/CameraController.luau').read_text(encoding='utf-8')

class DeathCameraM711(unittest.TestCase):
    def test_separate_life_gates(self):
        active = TOUCH.split('local function active()', 1)[1].split('local function cameraActive()', 1)[0]
        look = TOUCH.split('local function cameraActive()', 1)[1].split('local function refreshVisibility()', 1)[0]
        self.assertIn('inputAvailable() and character:GetAttribute("LifeState") == "Alive"', active)
        for state in ('Alive', 'Dying', 'DeathIdle', 'Dead'):
            self.assertIn(f'life == "{state}"', look)
        self.assertNotIn('Reviving', look)
        self.assertIn('if not inputAvailable() then return false end', look)

    def test_hidden_hud_does_not_consume_camera_touch(self):
        start = TOUCH.split('UserInputService.TouchStarted:Connect', 1)[1].split('UserInputService.TouchMoved:Connect', 1)[0]
        self.assertIn('not cameraActive()', start)
        self.assertIn('UiInputGuard.BlocksWorldInput(input, gameProcessed)', start)
        self.assertIn('if gameplay and (point.X', start)
        self.assertIn('if gameplay and Layout.IsMoveZone(', start)
        self.assertIn('elseif not pinchLocked and #lookFingers < 2 then', start)
        self.assertIn('cameraController.RotateTouch(current - previous)', TOUCH)
        self.assertIn('cameraController.PinchZoom(pinchGap, currentGap)', TOUCH)

    def test_death_edge_cancels_gameplay_and_preserves_later_camera_gesture(self):
        refresh = TOUCH.split('local function refreshVisibility()', 1)[1].split('local function bindCharacter', 1)[0]
        self.assertIn('(gui.Enabled and not enabled) or not cameraActive()', refresh)
        self.assertIn('gui.Enabled = enabled', refresh)
        reset = TOUCH.split('local function resetTouch()', 1)[1].split('local function inputAvailable()', 1)[0]
        for action in ('releaseStick()', 'actions.Clear()', 'SetAttackHeld("touch", false)', 'SetTouchJumpHeld(false)', 'setAutomatic(false)'):
            self.assertIn(action, reset)
        self.assertIn('ActionRegistry.SetListener(function(input, kind, onTap)\n        if not active() then return false end', TOUCH)
        self.assertIn('resetTouch()\n        for _, connection in characterConnections', TOUCH)

    def test_camera_releases_lock_before_target_tracking(self):
        render = CAM.split('local function updateCamera(_deltaTime', 1)[1].split('local CREATION_STAGES', 1)[0]
        self.assertLess(render.index('character:GetAttribute("LifeState") ~= "Alive"'), render.index('local focusPoint'))
        self.assertIn('clearAutoAim()', render.split('local focusPoint')[0])
        self.assertIn('setCameraOrbit(camera, currentRoot)', render)
        self.assertEqual(CAM.count('RunService:BindToRenderStep('), 2)
        self.assertNotIn('RunService', TOUCH)

if __name__ == '__main__': unittest.main()
