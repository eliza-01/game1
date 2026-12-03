"""M743 wiring: one authored palette, two distinct installer paths."""
import json
import unittest
from test_m740_water_tuner import src


class TunerPaletteM743(unittest.TestCase):
    def test_shared_editor_palette_is_bundled_not_runtime(self):
        manifest=json.loads(src('system/studio-plugin/plugin.project.json'))['tree']['modules']
        self.assertEqual(manifest['StudioColorPalette']['$path'],'modules/StudioColorPalette.luau')
        water=src('system/studio-plugin/modules/StudioWaterTuner.luau')
        fire=src('system/studio-plugin/fire-tuner/fire_bone.lua')
        install=src('system/studio-plugin/install-fire-tuner.ps1')
        self.assertIn('require(script.Parent.StudioColorPalette)',water)
        self.assertIn('Palette.Create(body',water)
        self.assertIn('change(field,Palette.Hex(color))',water)
        self.assertEqual(fire.count('__GAME1_COLOR_PALETTE__'),1)
        self.assertIn('modules\\StudioColorPalette.luau',install)
        self.assertIn('$bundle.Replace($paletteMarker',install)
        self.assertIn('Palette.Create(scroll',fire)
        self.assertIn('addPalette(stage[1] .. " color"',fire)
        self.assertIn('setBlockValue(key,color)',fire)
        self.assertIn('addObjectColor("Light color",activeLight,"Color")',fire)
        self.assertIn('addObjectColor("Primary color"',fire)
        self.assertIn('addObjectColor("Secondary color"',fire)
        self.assertIn('addPalette("Firefly color"',fire)
        self.assertIn('orb:SetAttribute("Color",color)',fire)
        self.assertNotIn('addColorChannel',fire)
        self.assertNotIn('StudioColorPalette',src('default.project.json'))

    def test_client_does_not_reject_height_and_ripples_remain_local(self):
        profile=src('src/shared/world/WaterProfile.luau')
        client=src('src/client/world/WaterSurfaceController.luau')
        renderer=src('src/shared/world/WaterSurfaceRenderer.luau')
        self.assertNotIn('Group Parts must share the same top Y',profile)
        self.assertIn('Profile.ValidatePart(part)',client)
        self.assertIn('y=b.y,start=now',renderer)
        self.assertIn('Profile.SameLevel(b.y,r.y)',renderer)


if __name__=='__main__': unittest.main()
