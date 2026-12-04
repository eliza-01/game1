"""M753: real shared water math/renderer on pitched, rolled and vertical faces."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from test_m740_water_tuner import src, adapt


class WaterOrientationM753(unittest.TestCase):
    def test_arbitrary_top_planes(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        code=src('system/verify/water_tuner_m740.lua').split('local function close',1)[0]
        for marker,module in (('-- PROFILE','WaterProfile'),('-- TEXTURES','WaterTextures'),('-- RENDERER','WaterSurfaceRenderer')):
            body=src('src/shared/world/'+module+'.luau')
            body=body.replace('local Profile = require(script.Parent.WaterProfile)','').replace('local Textures = require(script.Parent.WaterTextures)','')
            code=code.replace(marker,adapt(body))
        code+='\n'+src('system/verify/water_orientation_m753.lua')
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'m753.lua';file.write_text(code,encoding='utf-8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
