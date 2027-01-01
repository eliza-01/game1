"""M740: actual shared Luau logic on Lua engine doubles + Runtime XML transport."""
import base64
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from xml.etree import ElementTree as ET

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.location_runtime_build import RuntimePlaceBuilder
from services.water_runtime_validation import inventory
from test_location_runtime_build import fixture,part,sample_cframe


def src(path): return (ROOT/path).read_text(encoding='utf-8')


def adapt(code):
    # The new modules deliberately use ordinary Lua syntax apart from compound
    # assignments. This is a Lua engine-double check, not a Luau compiler.
    return re.sub(r'([A-Za-z_][\w.]*)\s*([+\-*/])=\s*([^;\n]+)',
                  lambda m: f'{m[1]} = {m[1]} {m[2]} {m[3]}',code)


class WaterTunerM740(unittest.TestCase):
    def test_shared_math_projection_cache_and_authoring(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        profile=src('src/shared/world/WaterProfile.luau')
        textures=src('src/shared/world/WaterTextures.luau').replace('local Profile = require(script.Parent.WaterProfile)','')
        renderer=src('src/shared/world/WaterSurfaceRenderer.luau').replace('local Profile = require(script.Parent.WaterProfile)','').replace('local Textures = require(script.Parent.WaterTextures)','')
        authoring=src('system/studio-plugin/modules/StudioWaterTuner.luau').split('function Tuner.new',1)[0].replace('local Profile = require(script.Parent.WaterProfile)','').replace('local Renderer = require(script.Parent.WaterSurfaceRenderer)','')
        authoring=authoring.replace('local Palette = require(script.Parent.StudioColorPalette)','')
        code=src('system/verify/water_tuner_m740.lua')
        for marker,value in (('-- PROFILE',profile),('-- TEXTURES',textures),('-- RENDERER',renderer),('-- AUTHORING',authoring)):
            code=code.replace(marker,adapt(value))
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'m740.lua';file.write_text(code,encoding='utf-8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=30)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_all_new_modules_parse_in_lua_compatibility_subset(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        names=['src/shared/world/'+s+'.luau' for s in ('WaterProfile','WaterTextures','WaterSurfaceRenderer')]
        names+=['src/client/world/WaterSurfaceController.luau','system/studio-plugin/modules/StudioWaterTuner.luau']
        with tempfile.TemporaryDirectory() as td:
            files=[]
            for i,name in enumerate(names):
                file=Path(td)/f'{i}.lua';file.write_text(adapt(src(name)),encoding='utf-8');files.append(file.as_posix())
            runner=Path(td)/'syntax.lua';runner.write_text('\n'.join('assert(loadfile('+json.dumps(p)+'))' for p in files))
            result=subprocess.run([lua,str(runner)],capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_runtime_preserves_water_attributes_and_rejects_preview(self):
        with tempfile.TemporaryDirectory() as td:
            root=Path(td);source,rows=fixture(root)
            tree=ET.parse(source);ws=tree.getroot().find("Item[@class='Workspace']")
            # Vertical Top face: verify exact orientation and properties survive Runtime Build.
            cframe=[100,20,30,1,0,0,0,0,-1,0,1,0]
            water=part(ws,'Water','Part',cframe,[17,0.2,12],referent='RBX_WATER')
            props=water.find('Properties')
            ET.SubElement(props,'BinaryString',name='Tags').text=base64.b64encode(b'Other\0Game1WaterSurface').decode()
            # AttributesSerialize is opaque to this compiler; names are length-prefixed in actual Roblox XML.
            ET.SubElement(props,'BinaryString',name='AttributesSerialize').text=base64.b64encode(b'\x02\0\0\0Game1WaterGroup\0Game1WaterProfile\0profile-data').decode()
            tree.write(source,encoding='utf-8',xml_declaration=True)
            builder=RuntimePlaceBuilder(root);meta=builder.inspect(rows)
            self.assertEqual(meta['waterSurfaceCount'],1)
            result=builder.prepare(rows,expected_sha=meta['sourceSha256'],snapshot_id=1,catalog_digest='test')
            self.assertEqual(inventory(tree),inventory(ET.parse(result['runtimePath'])))
            preview=ET.SubElement(water,'Item',{'class':'Texture','referent':'RBX_WATER_PREVIEW'})
            ET.SubElement(ET.SubElement(preview,'Properties'),'string',name='Name').text='Game1WaterLiveBase'
            tree.write(source,encoding='utf-8',xml_declaration=True)
            with self.assertRaisesRegex(ValueError,'Temporary water preview'): builder.inspect(rows)
            preview.find("Properties/string[@name='Name']").text='Game1WaterLivePattern'
            tree.write(source,encoding='utf-8',xml_declaration=True)
            with self.assertRaisesRegex(ValueError,'Temporary water preview Game1WaterLivePattern'): builder.inspect(rows)
            water.remove(preview);props.find("BinaryString[@name='AttributesSerialize']").text=base64.b64encode(b'not a profile').decode()
            tree.write(source,encoding='utf-8',xml_declaration=True)
            with self.assertRaisesRegex(ValueError,'missing water group/profile'): builder.inspect(rows)

    def test_build_wiring_and_runtime_ownership(self):
        modules=json.loads(src('system/studio-plugin/plugin.project.json'))['tree']['modules']
        for name in ('WaterProfile','WaterTextures','WaterSurfaceRenderer','StudioWaterTuner'):
            self.assertTrue((ROOT/'system/studio-plugin'/modules[name]['$path']).is_file())
        self.assertIn('StudioWaterTuner).new(plugin,toolbar)',src('system/studio-plugin/Game1Bridge.server.luau'))
        self.assertIn('WaterSurfaceController")).Start()',src('src/client/init.client.luau'))
        client=src('src/client/world/WaterSurfaceController.luau')
        self.assertIn('GetInstanceAddedSignal(Profile.Tag)',client)
        self.assertIn('GetInstanceRemovedSignal(Profile.Tag)',client)
        self.assertNotIn('GetDescendants',client)
        self.assertNotIn('RemoteEvent',client)
        self.assertIn('if not waiting[part]',client)
        self.assertIn('not generating',client)
        renderer=src('src/shared/world/WaterSurfaceRenderer.luau')
        self.assertIn('obj.Archivable = false',renderer)
        self.assertNotIn('SurfaceGui',renderer)
        self.assertIn('localObject("Texture",name,nil)',renderer)
        self.assertIn('layer.Rotation=transform.rotation',renderer)
        self.assertNotIn('ScaleType.Tile',renderer)
        self.assertNotIn('base.Size=UDim2',renderer)
        self.assertNotIn('Game1WaterLivePattern',renderer)
        self.assertNotIn('CreateEditableImage',renderer)
        self.assertNotIn('maxRipples',renderer)
        self.assertNotIn('Game1WaterLiveRipples',renderer)

if __name__=='__main__': unittest.main()
