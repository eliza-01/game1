"""M717: config transport, existing scheduler and one visual mask owner."""
from pathlib import Path
import copy, json, shutil, subprocess, sys, tempfile, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.location_streaming_config import LocationStreamingConfig, DEFAULT_SETTINGS, DEFAULT_LIGHT, settings_digest
from services.location_runtime_build import RuntimePlaceBuilder
from services.location_lod_manager import LocationLodManager
from services.lod_studio_preview import snapshot
from test_location_runtime_build import fixture
from test_location_lod_manager import Assets, Registry, PlaceRevisionStore

def read(path): return (ROOT/path).read_text(encoding='utf-8')

class WorldEffectsM717(unittest.TestCase):
    def test_roundtrip_and_validation(self):
        with tempfile.TemporaryDirectory() as temp:
            config=LocationStreamingConfig(Path(temp))
            old=copy.deepcopy(DEFAULT_SETTINGS); old.pop('light')
            config._write(old)
            self.assertEqual(config.read()['light'],DEFAULT_LIGHT)
            before=settings_digest(config.read())
            profile={'light':45,'fire':90,'sway':0,'firefly':60}
            config.save({'light':profile},[])
            self.assertEqual(config.read()['light'],profile)
            self.assertEqual(config.read()['workspace'],old['workspace'])
            self.assertNotEqual(before,settings_digest(config.read()))
            saved=config.path.read_bytes()
            for bad in ({**profile,'sway':-1},{**profile,'light':True},{**profile,'fire':1.5},{'light':100}):
                with self.assertRaises(ValueError): config.save({'light':bad},[])
                self.assertEqual(saved,config.path.read_bytes())

    def test_studio_and_runtime_transport(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp); manager=LocationLodManager(Assets(),Registry(PlaceRevisionStore(root)))
            first=snapshot(manager)
            profile={'light':55,'fire':95,'sway':65,'firefly':75}
            manager.streaming_config.save({'light':profile},[a['slug'] for a in manager.assets.items])
            second=snapshot(manager)
            self.assertEqual(second['light'],profile)
            self.assertNotEqual(second['digest'],first['digest'])
            source, rows=fixture(root)
            settings=copy.deepcopy(DEFAULT_SETTINGS); settings['light']=profile
            builder=RuntimePlaceBuilder(root); inspected=builder.inspect(rows,settings)
            result=builder.prepare(rows,expected_sha=inspected['sourceSha256'],snapshot_id=1,catalog_digest='m717',settings=settings)
            self.assertEqual(json.loads(Path(result['manifestPath']).read_text())['light'],profile)
            from xml.etree import ElementTree as ET
            marker=next(n for n in ET.parse(result['runtimePath']).iter('Item') if n.get('class')=='StringValue')
            self.assertEqual(json.loads(next(p.text for p in marker.findall('./Properties/string') if p.get('name')=='Value'))['light'],profile)

    def test_actual_lua_distance_and_composite(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,'system/verify/world_effect_lod_m717.lua'],cwd=ROOT,check=True,timeout=30)

    def test_wiring_and_scope(self):
        stream=read('src/client/world/LocationWorldStreamer.luau')
        self.assertEqual(stream.count('RunService.Heartbeat:Connect'),1)
        self.assertIn('if observe or readinessDue then observeEffects(position) end',stream)
        self.assertIn('EffectDistances.Configure(preview.data)',stream)
        sway=read('src/client/world/LandscapeSwayController.luau')
        self.assertIn('Graphics.Vfx() == "High"',sway)
        self.assertIn('model:PivotTo(frame)',sway)
        self.assertNotIn('PointLight',sway)
        self.assertIn('Distances.InRange("sway"',sway)
        orb=read('src/client/world/BoneOrbController.luau')
        self.assertIn('Distances.InRange("firefly"',orb)
        self.assertNotIn('GraphicsState',orb)
        ui=read('src/client/localization/GraphicsSettingsView.luau')
        self.assertIn('Graphics.SetVfx(quality)',ui)
        self.assertIn('ShadowsStub',ui)
        self.assertNotIn('CastShadow',ui)
        for name in ('light','fire','sway','firefly'):
            self.assertIn(f'id="lod-light-{name}"',read('system/control-center/static/index.html'))
if __name__=='__main__': unittest.main()
