"""M696 Runtime contracts and plain Lua track lifecycle; Studio Play is separate."""
from pathlib import Path
import copy
import shutil
import subprocess
import unittest
import test_m688_native_layer_catalog as fixtures
from services import native_layer_catalog as catalog
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
ANIM=ROOT/'src/client/character/animation'

class NativePlayerRuntime(unittest.TestCase):
    def test_native_lifecycle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,'system/verify/native_player_lower_track_m696.lua'],cwd=ROOT,check=True,timeout=10)

    def test_owner_and_observer_share_composition_scheduler(self):
        composer=(ANIM/'AttackUpperBodyComposer.luau').read_text()
        pipeline=(ANIM/'PlayerPosePipeline.luau').read_text()
        controller=(ANIM/'CharacterAnimationController.luau').read_text()
        remote=(ANIM/'RemotePlayerAttackController.luau').read_text()
        native=(ANIM/'NativePlayerLowerTrack.luau').read_text()
        self.assertLess(composer.index('NativePlayerLower.Prepare(nativeContext'),composer.index('local proxy, animator, proxyError = prepareProxy(visual)'))
        self.assertIn('if not native.owner then return end',composer)
        self.assertIn('native:Correct()',composer)
        self.assertIn('AimPoseController.AfterAnimation(dt)',pipeline)
        self.assertEqual(pipeline.count('RunService.PreSimulation:Connect'),1)
        self.assertEqual(pipeline.count('RunService.PreAnimation:Connect'),1)
        self.assertIn('context.fallback, "airborne"',controller)
        self.assertIn('timeline.playbackDuration, context',controller)
        self.assertIn('if not track and context and valid()',controller)
        self.assertIn('NativePlayerLower.PrewarmDescriptors(newCharacter)',controller)
        self.assertIn('if not state or not track or entry.native then return end',remote)
        self.assertIn('NativePlayerLower.FindReplicated(entry.model, plan)',remote)
        self.assertIn('if not self.owner then return end',native)
        self.assertNotIn(':LoadAnimation(',native)
        self.assertNotIn(':Clone()',native)
        self.assertNotIn(':GetDescendants()',native)
        self.assertIn('base.Speed * lower.Length / base.Length',(ANIM/'NativePlayerLocomotionBlend.luau').read_text())

    def test_validation_policy_change_does_not_change_content_key(self):
        f=fixtures.NativeLayerCatalogTest('test_catalog_is_source_scoped_and_current')
        f.setUp();self.addCleanup(f.doCleanups)
        job,lease=f.claim();first=f.publish(job,lease);f.verify(job,lease)
        revised=copy.deepcopy(job);revised['policy']='future-proof';revised['jobId']=catalog.digest(revised)
        f.jobs[:]=[revised];f.service=f.new_service()
        with patch.object(catalog,'PLAYER_POLICY','future-validation-policy'):
            job,lease=f.claim();second=f.publish(job,lease);f.verify(job,lease)
        self.assertEqual(first['contentKey'],second['contentKey'])
        self.assertEqual(first['assetId'],second['assetId'])
        f.create.assert_called_once()
