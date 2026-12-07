"""M772 settings migration, unbounded signed depth and custom swimming jumps."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore, normalize_player_swimming

class SwimmingM772(unittest.TestCase):
    def test_migration_preserves_user_values_and_registry(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);store=OptionsStore(root)
            before=store.update({'rotations':{'windmill_02':{'secondsPerRevolution':6}},'assetMechanics':{'gates_01':{'openSeconds':2.5}}})
            before['playerSwimming']={'enabled':True,'speedMultiplier':.7,'immersionStuds':2.75,'bobAmplitude':.05,'bobPeriod':3}
            store.manifest_path.write_text(json.dumps(before))
            store=OptionsStore(root);after=store.snapshot();swim=after['playerSwimming']
            self.assertEqual((swim['idleImmersionStuds'],swim['moveImmersionStuds'],swim['jumpHeightMultiplier']),(2.75,2.75,1))
            self.assertNotIn('immersionStuds',swim)
            self.assertEqual({k:v for k,v in before.items() if k!='playerSwimming'},{k:v for k,v in after.items() if k!='playerSwimming'})
            self.assertEqual(swim['speedMultiplier'],.7)
            saved=store.update({'playerSwimming':{'idleImmersionStuds':-8.5,'moveImmersionStuds':12.5,'jumpHeightMultiplier':.5}})
            self.assertEqual(OptionsStore(root).snapshot(),saved)
            lua=store.registry_path.read_text(encoding="utf-8")
            for field in ('idleImmersionStuds = -8.5','moveImmersionStuds = 12.5','jumpHeightMultiplier = 0.5'):
                self.assertIn(field,lua)
    def test_unbounded_finite_depth_and_partial_updates(self):
        for depth in (-1000,-.25,0,.1,3.5,1000):
            self.assertEqual(normalize_player_swimming({'idleImmersionStuds':depth})['idleImmersionStuds'],depth)
            self.assertEqual(normalize_player_swimming({'moveImmersionStuds':depth})['moveImmersionStuds'],depth)
        for field in ('idleImmersionStuds','moveImmersionStuds'):
            for bad in (True,'2',float('nan'),float('inf'),float('-inf')):
                with self.assertRaises(ValueError):normalize_player_swimming({field:bad})
        self.assertEqual(normalize_player_swimming({'idleImmersionStuds':-1},{'moveImmersionStuds':9})['moveImmersionStuds'],9)
        self.assertEqual(normalize_player_swimming({'immersionStuds':3,'idleImmersionStuds':0})['idleImmersionStuds'],0)
        for bad in (0,-1,5):
            with self.assertRaises(ValueError):normalize_player_swimming({'jumpHeightMultiplier':bad})
    def test_actual_controller_and_policy_with_lua_doubles(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('standalone Lua unavailable')
        text=(ROOT/'src/client/character/SurfaceSwimmingController.luau').read_text(encoding="utf-8")
        for old,new in [
            ('if moving then settings.moveImmersionStuds else settings.idleImmersionStuds','(moving and settings.moveImmersionStuds or settings.idleImmersionStuds)'),
            ('if trackedLevel ~= nil then math.max(Policy.ShoreImmersion,nextImmersion) else Policy.ShoreImmersion','(trackedLevel ~= nil and math.max(Policy.ShoreImmersion,nextImmersion) or Policy.ShoreImmersion)'),
            ('if moving then "SwimMove" else "SwimIdle"','(moving and "SwimMove" or "SwimIdle")')]:
            self.assertIn(old,text);text=text.replace(old,new)
        with tempfile.TemporaryDirectory() as tmp:
            file=Path(tmp)/'swim.lua';file.write_text(text)
            subprocess.run([lua,str(ROOT/'system/verify/swimming_jump_m772.lua'),str(ROOT/'src/shared/character/SurfaceSwimmingPolicy.luau'),str(file)],check=True,timeout=10)
    def test_ui_runtime_and_existing_jump_ownership(self):
        read=lambda p:(ROOT/p).read_text(encoding="utf-8")
        ui=read('system/control-center/static/mechanics.js');opts=read('src/shared/GameOptions.luau')
        for key in ('idleImmersionStuds','moveImmersionStuds'):
            self.assertRegex(ui,rf"\['{key}','[^']+','number'\]")
            self.assertIn(f'{key} = finite(source.{key},',opts)
        self.assertIn('if(min!==undefined)',ui);self.assertIn('if(max!==undefined)',ui)
        move=read('src/client/character/MovementController.luau')
        self.assertNotIn('Swimming',move[move.index('function MovementController.RequestJump()'):move.index('function MovementController.IsMoving()')])
        self.assertIn('if swimming then Swim.BeginJump(character,navigationRoot) end',move)
        self.assertIn('not Swim.IsJumpSuspended() and groundSensor',move)
        self.assertIn('jumpRequested or touchJumpHeld',move)
        self.assertEqual(move.count('PreSimulation:Connect('),1)
        contact=read('src/shared/character/SurfaceSwimmingContact.luau')
        self.assertIn('settings.idleImmersionStuds,settings.moveImmersionStuds',contact)
        self.assertIn('Policy.ShoreImmersion',contact)
