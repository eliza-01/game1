"""M683 authoring/validation; native Studio pose acceptance remains open."""
from pathlib import Path
import sys
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/tools'))
from native_layer_trial import profiles, upper_mask, published_clip, command, read_manifest


class NativeAnimationLayerTrial(unittest.TestCase):
    def test_live_catalog_candidates(self):
        male, gremlin = profiles()
        self.assertEqual((male['identity'], male['bridge']), ('human_male', 'spine_02'))
        self.assertEqual((gremlin['identity'], gremlin['bridge']), ('gremlin', 'spine.001'))
        self.assertEqual((male['sourceCarrier'], gremlin['sourceCarrier']), ('human_male_armature', 'metarig'))
        for profile in (male, gremlin):
            self.assertIn(profile['bridge'], profile['upper'])
            self.assertFalse(any('foot' in n.lower() for n in profile['upper']))
            self.assertTrue(any('hand' in n.lower() for n in profile['upper']))
            self.assertNotEqual(profile['run']['assetId'], profile['attack']['assetId'])

    def test_female_mask_uses_current_topology(self):
        female = next(a for a in read_manifest(ROOT, 'character-archetypes')['archetypes'] if a['id']=='human_female')
        parents, upper, bridge = upper_mask(female['skeleton']['bones'])
        self.assertIn(bridge, upper)
        self.assertNotIn(parents[bridge], upper)

    def test_reject_ambiguous_cycle_and_lower_branch(self):
        base = [dict(name='spine', parent=''), dict(name='spine.001', parent='spine'), dict(name='foot', parent='spine')]
        for bad in (base+[base[0]], [dict(name='spine',parent='spine')],
                    [dict(name='spine',parent='missing')],
                    base+[dict(name='foot2',parent='spine.001')]):
            with self.assertRaises(ValueError): upper_mask(bad)

    def test_unpublished_or_staged_revision_is_rejected(self):
        row=dict(id='attack', status='PUBLISHED', assetId='123', publishedSha256='old', sha256='new')
        with self.assertRaises(ValueError): published_clip({'clips':[row]}, 'attack')
        row['sha256']='old';row['status']='LOCAL_ONLY'
        with self.assertRaises(ValueError): published_clip({'clips':[row]}, 'attack')

    def test_compiler_tree_behavior(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_compiler_m683.lua'], cwd=ROOT, check=True, timeout=15)

    def test_command_is_explicitly_local_and_has_cleanup(self):
        script=command()
        for marker in ('RunService:IsStudio()', 'RunService:IsClient()', 'GetAnimationClipAsync', 'RegisterAnimationClip',
                       'folder:ClearAllChildren()', 'folder:Destroy()', 'localChannelsPass', 'bridgeWorld', 'legWorld', 'track.Length'):
            self.assertIn(marker, script)
        self.assertNotIn('FireServer(', script)
        self.assertNotIn('Publish', script)


if __name__ == '__main__': unittest.main()
