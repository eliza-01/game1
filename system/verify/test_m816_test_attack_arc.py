"""M816: TL's server-authoritative live angle, alongside existing radius.

Actual service and UI callback logic run with Roblox doubles; native Play is
not claimed. The M815 preview test executes the actual reticle/beam geometry.
"""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class TestAttackArcM816(unittest.TestCase):
    def test_actual_service_and_shared_input(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua unavailable')
        subprocess.run([lua, 'system/verify/test_loadout_arc_m816.lua'], cwd=ROOT, check=True, timeout=15)

    def test_current_weapon_attribute_is_the_single_combat_source(self):
        service = read('src/server/dev/TestLoadoutService.luau')
        ui = read('src/client/dev/TestLoadoutController.luau')
        equip = read('src/server/weapon/WeaponEquipService.luau')
        attack = read('src/server/combat/AttackService.luau')
        movement = read('src/client/character/MovementController.luau')
        preview = read('src/client/dev/MeleeDebugAim.luau')
        self.assertIn('character:SetAttribute("MeleeArcAngle", meleeArcFor(row))', equip)
        self.assertIn('character:SetAttribute("MeleeArcAngle", meleeArcFor(nil))', equip)
        self.assertIn('meleeArcAngleDegrees = meleeArcFor(row)', equip)
        self.assertIn('attribute = "MeleeArcAngle", field = "meleeArcAngleDegrees"', service)
        self.assertIn('actualMeleeArcAngleDegrees = character and tonumber(character:GetAttribute("MeleeArcAngle"))', service)
        self.assertIn('meleeArcAngleDegrees = tonumber(character:GetAttribute("MeleeArcAngle"))', service)
        self.assertIn('character:SetAttribute(spec.attribute, numeric)', service)
        self.assertIn('arc.OnServerInvoke = setTestAttackArc', service)
        self.assertIn('remotes:WaitForChild("SetTestAttackArc", 10)', ui)
        self.assertIn('arcRemote:InvokeServer(value, character, slug)', ui)
        self.assertIn('syncArcBox(result.meleeArcAngleDegrees)', ui)
        self.assertIn('"AttackRadius", "MeleeArcAngle"}', ui)
        self.assertIn('if arc ~= nil and (force == true or not arcBox:IsFocused()) then syncArcBox(arc) end', ui)
        self.assertIn('character:GetAttribute("MeleeArcAngle")', attack)
        self.assertIn('character:GetAttribute("MeleeArcAngle")', preview)
        self.assertIn('GetAttributeChangedSignal("MeleeArcAngle")', movement)
        self.assertNotIn('Game1TestAttackArcOverride', service)

    def test_ui_order_and_viewport_scrolling(self):
        ui = read('src/client/dev/TestLoadoutController.luau')
        self.assertIn('sectionCaption(body, "Test attack radius · studs", 194)', ui)
        self.assertIn('sectionCaption(body, "Test attack arc · degrees", 252)', ui)
        self.assertIn('radiusToggle.Position = UDim2.fromOffset(0, 310)', ui)
        self.assertIn('bindGeometryInput(arcBox, arcMinus, arcPlus, arcReset, "Arc", 5,', ui)
        self.assertIn('scroll.CanvasSize = UDim2.fromOffset(0, PANEL_EXPANDED_HEIGHT - 58)', ui)
        self.assertIn('math.min(PANEL_EXPANDED_HEIGHT, available)', ui)
        self.assertIn('scroll:GetPropertyChangedSignal("CanvasPosition")', ui)
        self.assertIn('body.Parent = scroll', ui)
        self.assertNotIn('SetTestAttackArc', read('src/server/combat/AttackService.luau'))


if __name__ == '__main__':
    unittest.main()
