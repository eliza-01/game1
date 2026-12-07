"""M771 custom surface swimming contracts; native physics is a separate acceptance."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from animation_core.common import classify_animation, filename_rule_catalog
from options_store import OptionsStore, PLAYER_SWIMMING_DEFAULTS, normalize_player_swimming
from mechanics.catalog import snapshot, permitted_source
from test_m470_versioned_common_animation_pipeline import setup

class SwimmingM771(unittest.TestCase):
    def test_existing_filename_contract_and_registration_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp); store=setup(root)
            for char in ('human_male','human_female'):
                folder=root/char;folder.mkdir()
                rules={r['canonicalFilename'] for r in filename_rule_catalog(char)}
                for slot in ('swim_idle','swim_move','swim_death','jump_start'):
                    name=f'{char}_base_{slot}_01.rbxm'
                    self.assertIn(name,rules)
                    parsed=classify_animation(Path(name),char)
                    self.assertEqual((parsed['scope'],parsed['slot'],parsed['variant']),('base',slot,1))
                    (folder/name).write_bytes(name.encode())
                items=store.preview_folder(char,str(folder))['items']
                self.assertEqual(len(items),4)
                self.assertEqual(store.register_selected(char,str(folder),items)['count'],4)
            with store.connect() as db:
                db.execute("UPDATE animation_clips SET asset_id='123456789',published_sha256=sha256,moderation_state='Approved'")
            store.export()
            lua=(root/'src/shared/character/CharacterAnimationRegistry.luau').read_text()
            for char in ('human_male','human_female'):
                for slot in ('swim_idle','swim_move','swim_death','jump_start'):
                    self.assertIn(f'{char}__base__{slot}__01',lua)

    def test_options_upgrade_preserves_existing_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);store=OptionsStore(root)
            old=store.update({'rotations':{'windmill_02':{'secondsPerRevolution':6}},'assetMechanics':{'gates_01':{'openSeconds':2}}})
            old.pop('playerSwimming');store.manifest_path.write_text(json.dumps(old))
            store=OptionsStore(root);new=store.snapshot()
            self.assertEqual(new.pop('playerSwimming'),PLAYER_SWIMMING_DEFAULTS)
            self.assertEqual(new,old)
            saved=store.update({'playerSwimming':{'speedMultiplier':0.75}})
            self.assertEqual(saved['playerSwimming']['speedMultiplier'],0.75)
            self.assertEqual(saved['rotations'],old['rotations'])
            self.assertEqual(saved['assetMechanics'],old['assetMechanics'])
            self.assertIn('playerSwimming =',store.registry_path.read_text())
            self.assertEqual(OptionsStore(root).snapshot(),saved)

    def test_settings_validate_and_merge(self):
        for bad in ({'enabled':1},{'speedMultiplier':0},{'immersionStuds':float('nan')},{'bobPeriod':0},{'bobAmplitude':1},{'unknown':0}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):normalize_player_swimming(bad)
        self.assertEqual(normalize_player_swimming({'bobAmplitude':0},{'speedMultiplier':.8})['speedMultiplier'],.8)

    def test_geometry_and_vertical_solver(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('standalone Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/surface_swimming_m771.lua'),str(ROOT/'src/shared/character/SurfaceSwimmingPolicy.luau')],check=True,timeout=10)

    def test_integration_ownership(self):
        read=lambda p:(ROOT/p).read_text()
        move=read('src/client/character/MovementController.luau')
        swim=read('src/client/character/SurfaceSwimmingController.luau')
        index=read('src/shared/world/WaterSwimIndex.luau')
        self.assertIn('Swim.Update(',move);self.assertEqual(move.count('PreSimulation:Connect('),1)
        for code in (swim,index):
            for forbidden in ('SwimController','BuoyancySensor','HumanoidStateType.Swimming','Heartbeat:Connect','PreSimulation:Connect','RemoteEvent','Instance.new("Part")','PivotTo('):
                self.assertNotIn(forbidden,code)
        self.assertIn('Grid.new(64)',index);self.assertIn('GetInstanceRemovedSignal',index)
        self.assertIn('force:Destroy()',swim);self.assertIn('MaintainLinearMomentum = originalMomentum',swim)
        self.assertIn('SurfaceSwimmingContact',read('src/server/combat/AttackService.luau'))
        self.assertIn('DeathInWater',read('src/server/character/CharacterService.luau'))
        ctrl=read('src/client/character/animation/CharacterAnimationController.luau')
        self.assertIn('"swim_death"',ctrl);self.assertIn('request.waterFallback',ctrl)

    def test_mechanics_source_links(self):
        domain=next(x for x in snapshot()['domains'] if x['id']=='character')
        row=next(x for x in domain['items'] if 'swim' in x['id'])
        for source in row['sources']:
            self.assertEqual(permitted_source(row['id'],source['id']),(source['path'],source['title']))
            self.assertTrue((ROOT/source['path']).is_file())
