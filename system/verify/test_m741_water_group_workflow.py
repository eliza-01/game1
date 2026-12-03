"""M741 actual Studio UI event handlers on widget doubles (no native rendering)."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from test_m740_water_tuner import src, adapt


class WaterGroupWorkflowM741(unittest.TestCase):
    def test_create_add_second_group_discard_remove_and_delete(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        prefix = src('system/verify/water_tuner_m740.lua').split('local function close', 1)[0]
        for marker, module in (('-- PROFILE', 'WaterProfile'), ('-- TEXTURES', 'WaterTextures'), ('-- RENDERER', 'WaterSurfaceRenderer')):
            body = src('src/shared/world/' + module + '.luau')
            body = body.replace('local Profile = require(script.Parent.WaterProfile)', '').replace('local Textures = require(script.Parent.WaterTextures)', '')
            prefix = prefix.replace(marker, adapt(body))
        tuner = src('system/studio-plugin/modules/StudioWaterTuner.luau')
        tuner = tuner.replace('local Profile = require(script.Parent.WaterProfile)', '').replace('local Renderer = require(script.Parent.WaterSurfaceRenderer)', '').rsplit('return Tuner', 1)[0]
        tuner = tuner.replace('local Palette = require(script.Parent.StudioColorPalette)', '')
        palette = src('system/studio-plugin/modules/StudioColorPalette.luau')
        script = prefix + '\nlocal Palette=(function()\n' + palette + '\nend)()\n' + src('system/verify/water_group_ui_m741.lua').replace('-- TUNER', adapt(tuner))
        with tempfile.TemporaryDirectory() as td:
            file = Path(td) / 'm741.lua'
            file.write_text(script, encoding='utf-8')
            result = subprocess.run([lua, str(file)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
