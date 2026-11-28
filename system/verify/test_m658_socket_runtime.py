"""World socket startup A/B contract; native acceptance remains separate."""
import json, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore, normalize_socket_runtime

def read(path): return (ROOT/path).read_text(encoding='utf-8')
class WorldSocketRuntime(unittest.TestCase):
    def test_migrate_default_roundtrip_and_independent_ranges(self):
        with tempfile.TemporaryDirectory() as temp:
            store=OptionsStore(Path(temp)); data=store.snapshot(); data.pop('socketRuntime')
            store.manifest_path.write_text(json.dumps(data),encoding='utf-8')
            store=OptionsStore(Path(temp)); self.assertEqual(store.snapshot()['socketRuntime'],{'enabled':True})
            for value in (False,True):
                saved=store.update({'socketRuntime':{'enabled':value}})
                self.assertEqual(saved['socketRanges'],data['socketRanges'])
                self.assertEqual(saved['debugUi'],data['debugUi'])
                self.assertEqual(OptionsStore(Path(temp)).snapshot()['socketRuntime'],{'enabled':value})
                self.assertIn('socketRuntime = table.freeze({\n\t\tenabled = '+str(value).lower(),store.registry_path.read_text())
                store.update({'socketRanges':{'house':{'chest_01_socket':{'useRadius':9}}}})
                self.assertEqual(store.snapshot()['socketRuntime'],{'enabled':value})
                data=store.snapshot()
    def test_strict_validation(self):
        for bad in (None, False, [], {'enabled':1}, {'enabled':'false'}, {'enabled':None}, {'other':True}):
            with self.assertRaises(ValueError): normalize_socket_runtime(bad)
        with tempfile.TemporaryDirectory() as temp:
            store=OptionsStore(Path(temp)); before=(store.manifest_path.read_bytes(),store.registry_path.read_bytes())
            with self.assertRaises(ValueError):store.update({'socketRuntime':{'enabled':'false'}})
            self.assertEqual(before,(store.manifest_path.read_bytes(),store.registry_path.read_bytes()))
    def test_actual_bootstrap_with_lua_doubles(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('standalone Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/socket_runtime_m658.lua'),str(ROOT/'src/server/bootstrap/ServiceCatalog.luau'),str(ROOT/'src/client/init.client.luau')],check=True,timeout=15)
    def test_independent_visuals_and_debug(self):
        self.assertIn('return (Registry.socketRuntime or {}).enabled ~= false',read('src/shared/GameOptions.luau'))
        wind=read('src/client/world/WindmillVisualController.luau')
        self.assertIn('if socketsEnabled then Door.Bind(model) else nil',wind)
        self.assertIn('Rotor.Update(rotor, now, settings.secondsPerRevolution)',wind)
        self.assertIn('if socketsEnabled then visuals[proxy] = mesh end',read('src/client/world/DoorInteractionRaycast.luau'))
        self.assertIn('if socketsEnabled then\n        local HouseSocketDebugController',read('src/client/dev/TestLoadoutController.luau'))
        self.assertIn('worldSocketsEnabled=Options.WorldSocketsEnabled()',read('src/client/dev/PerformanceSnapshot.luau'))
        self.assertIn('World sockets: %s',read('src/client/dev/LodDebugController.luau'))
    def test_ui_save_is_separate_and_risk_visible(self):
        html=read('system/control-center/static/index.html'); js=read('system/control-center/static/options.js')
        for item in ('option-sockets-runtime-on','option-sockets-runtime-off','option-sockets-runtime-save','option-sockets-runtime-state','option-sockets-global-warning'):
            self.assertEqual(html.count('id="'+item+'"'),1);self.assertIn(item,js)
        self.assertIn('name="socket-runtime"',html); self.assertIn('if(warning&&!confirm(',js)
        self.assertIn('game1OptionsSave({socketRanges:change}',js)
        self.assertIn('game1OptionsSave({socketRuntime:',js)
