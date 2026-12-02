"""M730: shared presentation ownership, character profile transport and observer lifecycle."""
from pathlib import Path
import copy,json,shutil,subprocess,sys,tempfile,unittest
from xml.etree import ElementTree as ET
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.location_streaming_config import LocationStreamingConfig,DEFAULT_SETTINGS,DEFAULT_CHARACTERS,settings_digest
from services.location_runtime_build import RuntimePlaceBuilder
from services.location_lod_manager import LocationLodManager
from services.lod_studio_preview import snapshot
from test_location_runtime_build import fixture
from test_location_lod_manager import Assets,Registry,PlaceRevisionStore

def read(path):return (ROOT/path).read_text(encoding='utf-8')

class CharacterLodM730(unittest.TestCase):
    def test_profile_roundtrip_and_validation(self):
        with tempfile.TemporaryDirectory() as temp:
            config=LocationStreamingConfig(Path(temp))
            old=copy.deepcopy(DEFAULT_SETTINGS);old.pop('characters');config._write(old)
            self.assertEqual(config.read()['characters'],DEFAULT_CHARACTERS)
            before=settings_digest(config.read())
            profile={'faceFull':10,'faceMedium':25,'faceFar':45,'hide':180,'hysteresis':8}
            config.save({'characters':profile},[])
            self.assertEqual(config.read()['characters'],profile)
            self.assertEqual(config.read()['light'],old['light'])
            self.assertNotEqual(before,settings_digest(config.read()))
            saved=config.path.read_bytes()
            for bad in ({**profile,'faceFar':25},{**profile,'hide':50},{**profile,'hysteresis':101},{**profile,'faceFull':True},{'hide':200}):
                with self.assertRaises(ValueError):config.save({'characters':bad},[])
                self.assertEqual(saved,config.path.read_bytes())

    def test_studio_and_runtime_transport(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);manager=LocationLodManager(Assets(),Registry(PlaceRevisionStore(root)))
            first=snapshot(manager)
            profile={'faceFull':10,'faceMedium':25,'faceFar':45,'hide':180,'hysteresis':8}
            manager.streaming_config.save({'characters':profile},[a['slug'] for a in manager.assets.items])
            second=snapshot(manager)
            self.assertEqual(second['characters'],profile);self.assertNotEqual(second['digest'],first['digest'])
            source,rows=fixture(root)
            settings=copy.deepcopy(DEFAULT_SETTINGS);settings['characters']=profile
            builder=RuntimePlaceBuilder(root);inspected=builder.inspect(rows,settings)
            result=builder.prepare(rows,expected_sha=inspected['sourceSha256'],snapshot_id=1,catalog_digest='m730',settings=settings)
            self.assertEqual(json.loads(Path(result['manifestPath']).read_text(encoding='utf8'))['characters'],profile)
            marker=next(n for n in ET.parse(result['runtimePath']).iter('Item') if n.get('class')=='StringValue')
            payload=json.loads(next(p.text for p in marker.findall('./Properties/string') if p.get('name')=='Value'))
            self.assertEqual(payload['characters'],profile)

    def test_actual_observer_and_mask(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Standalone Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/remote_character_lod_m730.lua'),str(ROOT)],check=True,timeout=20)

    def test_wiring_and_ownership(self):
        stream=read('src/client/world/LocationWorldStreamer.luau')
        self.assertEqual(stream.count('RunService.Heartbeat:Connect'),1)
        for token in ('CharacterDistances.Configure(manifest)','CharacterDistances.Configure(preview.data)','RemoteCharacterLod.Reset()','RemoteCharacterLod.Observe'):self.assertIn(token,stream)
        for path in ('src/shared/world/StudioLodPreviewContract.luau','src/shared/world/LocationRuntimeManifestContract.luau'):
            self.assertIn('CharacterPolicy.Valid',read(path))
        remote=read('src/client/character/RemoteCharacterLod.luau')
        for token in ('FireServer','Heartbeat:Connect','CanCollide =','SetNetworkOwner','Animator:','StopAllAnimations'):
            self.assertNotIn(token,remote)
        attack=read('src/client/character/animation/RemotePlayerAttackController.luau')
        self.assertIn('watch(RemoteLod.Attribute',attack);self.assertIn('entry.generation == generation',attack)
        self.assertIn('AimPose.DropObserver',attack);self.assertIn('Phase.Resolve(state, Workspace:GetServerTimeNow())',attack)
        face=read('src/client/character/animation/FaceAnimationController.luau')
        self.assertIn('GetAttributeChangedSignal(RemoteLod.Attribute)',face);self.assertIn('DescendantRemoving:Connect(changed)',face)
        self.assertIn('GetPlayingAnimationTracks()',face)
        for key in DEFAULT_CHARACTERS:self.assertIn(f'id="lod-characters-{key}"',read('system/control-center/static/index.html'))
        for old in ('MnpcLocalVisibility','MnpcLodMask'):
            self.assertFalse((ROOT/'src/client/actor'/f'{old}.luau').exists())
            self.assertFalse(any(old in p.read_text(encoding='utf8') for p in (ROOT/'src/client').rglob('*.luau')))

if __name__=='__main__':unittest.main()
