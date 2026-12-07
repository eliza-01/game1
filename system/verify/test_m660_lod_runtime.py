"""Config producer/consumer contracts and executable Lua observation oracle."""
from pathlib import Path
import json, shutil, subprocess, sys, tempfile, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore, normalize_static_world_lod

class StaticWorldLod(unittest.TestCase):
    def test_options_migration_and_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            store=OptionsStore(Path(tmp))
            old=store.snapshot(); old.pop('staticWorldLod')
            store.manifest_path.write_text(json.dumps(old),encoding='utf8')
            store=OptionsStore(Path(tmp))
            self.assertEqual(store.snapshot()['staticWorldLod'],{'intervalMs':500,'movementStuds':2})
            store.update({'staticWorldLod':{'intervalMs':750,'movementStuds':3.5}})
            store=OptionsStore(Path(tmp))
            self.assertEqual(store.snapshot()['staticWorldLod'],{'intervalMs':750,'movementStuds':3.5})
            self.assertRegex(store.registry_path.read_text(),r'staticWorldLod = table.freeze\(\{\s+intervalMs = 750,\s+movementStuds = 3.5,')
            store.update({'staticWorldLod':{'movementStuds':0}})
            self.assertEqual(store.snapshot()['staticWorldLod'],{'intervalMs':750,'movementStuds':0})
            before=store.manifest_path.read_bytes(),store.registry_path.read_bytes()
            for bad in ({'intervalMs':49},{'intervalMs':True},{'intervalMs':500.5},{'movementStuds':float('nan')},{'movementStuds':-1},{'other':1}):
                with self.assertRaises(ValueError): store.update({'staticWorldLod':bad})
                self.assertEqual(before,(store.manifest_path.read_bytes(),store.registry_path.read_bytes()))
    def test_production_oracle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua 5.3 not installed')
        subprocess.run([lua,'system/verify/lod_runtime_m660.lua'],cwd=ROOT,check=True)
    def test_wiring(self):
        read=lambda p:(ROOT/p).read_text(encoding='utf8')
        html=read('system/control-center/static/index.html'); js=read('system/control-center/static/options.js')
        for key in ('option-static-lod-interval','option-static-lod-movement','option-static-lod-save'):
            self.assertEqual(html.count(f'id="{key}"'),1); self.assertIn(key,js)
        self.assertIn('staticWorldLod',js); self.assertRegex(html,r'options\.js\?v=\d+')
        stream=read('src/client/world/LocationWorldStreamer.luau')
        self.assertNotIn('CurrentCamera',stream); self.assertIn('Options.StaticWorldLodSettings()',stream)
        self.assertLess(stream.index('pcall(stepMnpc'),stream.index('checkMovement(root,position,now,warp)'))
        self.assertIn('if runtimeWork:HasWork()',stream)
        self.assertNotIn('CurrentCamera',read('src/client/world/StudioLodPreviewAdapter.luau'))
        for p in ('src/server/world/HouseElevatorService.luau','src/server/world/HouseSocketService.luau','src/server/dev/GameplayTestArena.luau'):
            self.assertIn('WorldWarp.Mark(character)',read(p))
        self.assertIn('staticWorldLod',read('assets/manifests/options.json'))
        self.assertIn('staticWorldLod',read('src/shared/GameOptionsRegistry.luau'))
if __name__=='__main__': unittest.main()
