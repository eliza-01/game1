from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

class M669(unittest.TestCase):
    def test_actual_repeat_targeting_and_icon_art(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('stock Lua interpreter unavailable')
        # Narrow, explicit adapter for Roblox annotations and one if-expression.
        code=read('src/client/character/MobileAutoAimTargeting.luau')
        code=code.replace('return if root and root:IsA("BasePart") then root else nil','return root and root:IsA("BasePart") and root or nil')
        code=re.sub(r': \(Model\?, BasePart\?\)', '', code)
        code=re.sub(r': (?:Model|BasePart|Vector3|Bone|number|boolean)\??(?=[,)=\s])', '', code)
        with tempfile.TemporaryDirectory() as temp:
            target=Path(temp)/'target.lua';target.write_text(code,encoding='utf8')
            subprocess.run([lua,'system/verify/m669_hotfix_oracle.lua',str(target)],cwd=ROOT,check=True,timeout=15)

    def test_attack_stop_is_not_aim_stop_or_attack_cancel(self):
        attack=read('src/client/combat/AttackController.luau')
        tick=attack.split('local function updateAutomatic(',1)[1].split('function AttackController.Start',1)[0]
        self.assertIn('repeatInput.IsAutomatic()',tick)
        self.assertIn('cameraController.AutoAimFocus()',tick)
        self.assertIn('Targeting.AttackAnchor(character,target)',tick)
        self.assertIn('movementController.CanAutomaticTravel()',tick)
        self.assertIn('repeatInput.SetAutomatic(false)',tick)
        self.assertIn('repeatInput.ShouldAttempt(now, false, automaticReady)',attack)
        for forbidden in ('repeatInput.Clear()','finishPresentation(','ToggleAutoAim','FireServer'):
            self.assertNotIn(forbidden,tick)
        touch=read('src/client/character/MobileInputController.luau')
        callback=touch.split('attackController.AutomaticAttackChanged(function(enabled)',1)[1].split('end)',1)[0]
        self.assertIn('view.SetAutomatic(enabled)',callback)
        self.assertNotIn('cameraController',callback)
        camera=read('src/client/character/CameraController.luau')
        death=camera.split('if autoAimModel and not focusPoint then',1)[1].split('if focusPoint then',1)[0]
        self.assertIn('life == "Dying"',death)
        self.assertIn('life == "DeathIdle"',death)
        self.assertIn('acquireAutoAim()',death)
        self.assertNotIn('AutomaticAttack',camera)
        approach=read('src/client/combat/AutomaticAttackApproach.luau')
        self.assertIn('local SAMPLE_INTERVAL = .10',approach)
        self.assertNotIn('HasAttackTarget',attack)
        self.assertEqual(attack.count('RunService.RenderStepped:Connect'),1)

    def test_everyday_reverse_input_faces_travel(self):
        move=read('src/client/character/MovementController.luau')
        self.assertIn('travel:Dot(aim) <= threshold',move)
        self.assertIn('axis.Magnitude == 0 and acceptsAutomaticTravel()',move)
        self.assertIn('not manualMovementHeld() and isGrounded()',move)
        self.assertIn('touchMovementActive or jumpRequested or touchJumpHeld',move)
        self.assertNotIn('axis = Vector2.new(0, -1)',move)
        self.assertIn('controllerManager.FacingDirection = if backwardActive then -moveDirection.Unit else moveDirection',move)
        self.assertIn('local walkActive = walkModifierActive or backwardActive',move)
        self.assertIn('local nextDirectionMode = backwardActive and "Backward" or "Forward"',move)

    def test_shared_authored_art_consumers(self):
        renderer=read('src/client/HudIcons.luau')
        for token in ('CreateEditableImage(', 'AssetService'):
            self.assertNotIn(token,renderer)
        self.assertNotRegex(renderer, r'rbxassetid://[0-9]+')  # generated registry owns actual ID
        self.assertIn('canvas.Active = false',renderer)
        self.assertIn('UIAspectRatioConstraint',renderer)
        for file in ('character/mobile/MobileControlsView','world/HouseSocketPromptController','weapon/MobileWeaponSlots','weapon/WeaponSelectionController','localization/SettingsLauncherView','character/CharacterCreationAppearanceView','character/CharacterCreationColorPalette','world/FloatingResourceFeedback'):
            self.assertIn('WaitForChild("HudIcons")',read('src/client/'+file+'.luau'),file)
        for path in ('HudSvgIcons','world/HouseInteractionIconData','character/mobile/MobileActionIconData'):
            self.assertFalse((ROOT/'src/client'/(path+'.luau')).exists())

if __name__=='__main__': unittest.main()
