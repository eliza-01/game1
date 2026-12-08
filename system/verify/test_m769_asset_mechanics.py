"""M769 authoring/config/LOD and actual gate modules with deterministic Lua doubles."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore, normalize_asset_mechanics
from mechanics.catalog import snapshot, permitted_source
from services.location_streaming_config import (DEFAULT_SETTINGS, LocationStreamingConfig,
    runtime_mode, catalog_mode, resolve_catalog_modes)


def read(path):return (ROOT/path).read_text(encoding='utf-8')


class AssetMechanicsM769(unittest.TestCase):
    def test_move_catalog_preserves_all_existing_windmill_sources(self):
        domains={row['id']:row for row in snapshot()['domains']}
        self.assertNotIn('windmill',domains)
        self.assertEqual([x['assetId'] for x in domains['assets']['items']],['windmill_02','gates_01','grass_02'])
        for item in domains['assets']['items']:
            for source in item['sources']:
                self.assertEqual(permitted_source(item['id'],source['id']),(source['path'],source['title']))
                self.assertTrue((ROOT/source['path']).is_file())

    def test_ui_move_no_dangling_options_bindings(self):
        html=read('system/control-center/static/index.html');old=read('system/control-center/static/options.js')
        new=read('system/control-center/static/mechanics.js')
        self.assertNotIn('data-option-section="rotations"',html)
        self.assertNotIn('option-rotation-',old)
        for name in ('secondsPerRevolution','openSeconds','closeSeconds','reverse','/api/options'):
            self.assertIn(name,new)
        self.assertIn("if(state.domain==='windmill')state.domain='assets'",new)

    def test_validation_and_partial_updates(self):
        self.assertEqual(normalize_asset_mechanics({})['gates_01'],{'openSeconds':1.0,'closeSeconds':1.0,'reverse':False,'openDistance':12.0,'closeDistance':16.0})
        for update in ({'other':{}},{'gates_01':{'unknown':1}}, {'gates_01':{'reverse':1}},
                       *({'gates_01':{'openSeconds':v}} for v in (0,-1,10.01,True,float('inf'),float('nan'),'1'))):
            with self.subTest(update=update),self.assertRaises(ValueError):normalize_asset_mechanics(update)
        self.assertEqual(normalize_asset_mechanics({'gates_01':{'openSeconds':2}}, {'gates_01':{'closeSeconds':3}})['gates_01'],
                         {'openSeconds':2.0,'closeSeconds':3.0,'reverse':False,'openDistance':12.0,'closeDistance':16.0})

    def test_store_upgrade_no_loss_of_existing_windmill_or_unrelated_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            store=OptionsStore(Path(tmp))
            old=store.update({'rotations':{'windmill_02':{'enabled':False,'secondsPerRevolution':6}}})
            old.pop('assetMechanics')
            store.manifest_path.write_text(json.dumps(old),encoding='utf-8')
            store=OptionsStore(Path(tmp));upgraded=store.snapshot()
            self.assertEqual({k:v for k,v in upgraded.items() if k!='assetMechanics'},old)
            saved=store.update({'assetMechanics':{'gates_01':{'openSeconds':0.75,'closeSeconds':2,'reverse':True}}})
            self.assertEqual(saved['rotations'],old['rotations'])
            self.assertIn('openSeconds = 0.75',store.registry_path.read_text(encoding='utf-8'))
            self.assertIn('closeSeconds = 2',store.registry_path.read_text(encoding='utf-8'))
            self.assertIn('reverse = true',store.registry_path.read_text(encoding='utf-8'))
            self.assertEqual(OptionsStore(Path(tmp)).snapshot()['assetMechanics'],saved['assetMechanics'])
            self.assertEqual(store.update({'rotations':{'windmill_02':{'secondsPerRevolution':7}}})['assetMechanics'],saved['assetMechanics'])

    def test_moving_gate_is_never_compiled_as_static_even_with_saved_override(self):
        settings=copy.deepcopy(DEFAULT_SETTINGS);settings['modes']['gates_01']='lod1'
        self.assertEqual(runtime_mode(settings,'gates_01'),'off')
        self.assertEqual(runtime_mode(settings,'windmill_02'),'full')
        self.assertEqual(catalog_mode({'slug':'gates_01','lod1':{'modelAssetId':'123','status':'PUBLISHED'}}),'off')
        result=resolve_catalog_modes(settings,{'gates_01':'lod1','windmill_02':'full'})
        self.assertEqual(result['modes']['gates_01'],'off');self.assertEqual(result['modes']['windmill_02'],'full')
        with tempfile.TemporaryDirectory() as tmp:
            store=LocationStreamingConfig(tmp)
            saved=store.save({'modes':{'gates_01':'full','windmill_02':'full'}},{'gates_01','windmill_02'})
            self.assertEqual(saved['modes']['gates_01'],'off');self.assertEqual(saved['modes']['windmill_02'],'full')

    def test_runtime_contract_and_existing_interaction(self):
        src=read('src/server/world/GateDoorService.luau');assembly=read('src/server/world/GatePivotAssembly.luau')
        self.assertIn('Proximity.DistanceSquared(entry.binding,position)',src)
        self.assertIn('Environment.Observe',src);self.assertEqual(src.count('TweenService:Create'),1)
        self.assertNotIn('Heartbeat',src);self.assertNotIn('RenderStepped',src);self.assertNotIn('Instance.new("Part")',src)
        self.assertIn('pair.handle:PivotTo(frame*pair.handleOffset)',assembly)
        self.assertNotIn('GateInteractionContract',read('src/shared/world/SocketVolumeBindings.luau'))
        self.assertNotIn('Game1GateOpeningSize=true',read('src/client/world/SocketSpatialRegistry.luau'))
        self.assertNotIn('domain == "gate"',read('src/client/world/HouseSocketPromptController.luau'))
        self.assertNotIn('if socketsEnabled then require(world:WaitForChild("GateDoorService")).Start()',read('src/server/bootstrap/ServiceCatalog.luau'))
        for old in ('ProximityPrompt','RemoteEvent','Instance.new("Attachment")','OnServerEvent'):
            self.assertNotIn(old,src)
        self.assertEqual(src.count('task.spawn('),1)
        self.assertIn('grid:Query(position.X,position.Z)',src)

    def test_m785_gate_does_not_override_authored_collision(self):
        src=read('src/server/world/GateDoorService.luau')
        for prop in ('CanCollide','CanQuery','CanTouch','CollisionFidelity','CollisionGroup'):
            self.assertNotRegex(src,rf'\.{prop}\s*=')
        self.assertIn('part.Anchored=true',src)
        self.assertIn('part.Anchored=anchored',src)

    def test_m770_distances_and_migration(self):
        for row in ({'openDistance':16},{'closeDistance':12},{'openDistance':True},
                    {'closeDistance':101},{'closeDistance':float('nan')},{'openDistance':0}):
            with self.subTest(row=row),self.assertRaises(ValueError):
                normalize_asset_mechanics({'gates_01':row})
        with tempfile.TemporaryDirectory() as tmp:
            store=OptionsStore(Path(tmp))
            old=store.update({'assetMechanics':{'gates_01':{'openSeconds':2,'closeSeconds':3,'reverse':True}}})
            row=old['assetMechanics']['gates_01'];row.pop('openDistance');row.pop('closeDistance')
            store.manifest_path.write_text(json.dumps(old),encoding='utf-8')
            store=OptionsStore(Path(tmp));upgraded=store.snapshot()['assetMechanics']['gates_01']
            self.assertEqual(upgraded,{'openSeconds':2.0,'closeSeconds':3.0,'reverse':True,'openDistance':12.0,'closeDistance':16.0})
            saved=store.update({'assetMechanics':{'gates_01':{'openDistance':20,'closeDistance':24}}})
            self.assertEqual(saved['rotations'],old['rotations'])
            self.assertIn('openDistance = 20',store.registry_path.read_text(encoding='utf-8'))
            self.assertIn('closeDistance = 24',store.registry_path.read_text(encoding='utf-8'))
            self.assertEqual(OptionsStore(Path(tmp)).snapshot()['assetMechanics'],saved['assetMechanics'])


    def test_m783_registered_arch_collision_under_engine_doubles(self):
        lua=shutil.which('lua') or shutil.which('texlua')
        if not lua:self.skipTest('standalone Lua interpreter unavailable; Studio acceptance remains required')
        subprocess.run([lua,str(ROOT/'system/verify/gates_m769.lua'),str(ROOT),'blueprint'],check=True,timeout=20)
        subprocess.run([lua,str(ROOT/'system/verify/gates_m769.lua'),str(ROOT),'mixed'],check=True,timeout=20)

    def test_actual_lua_modules_under_engine_doubles(self):
        lua=shutil.which('lua') or shutil.which('texlua')
        if not lua:self.skipTest('standalone Lua interpreter unavailable; Studio acceptance remains required')
        subprocess.run([lua,str(ROOT/'system/verify/gates_m769.lua'),str(ROOT)],check=True,timeout=20)

if __name__=='__main__':unittest.main()
