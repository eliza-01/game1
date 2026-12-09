"""M797a: real catalog and protocol-3 claim; no cloud or Studio writes."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'system/tools'), str(ROOT / 'system/control-center')]
from native_layer_trial import upper_mask, UnsupportedUpperBodyTopology, read_manifest
from native_layer_batch import inventory
from services.native_layer_catalog import NativeLayerCatalog, plan_jobs
from api.write_animations import route


class NativeLayerTopologyM797a(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rigs = {r['slug']: json.loads(r['skeleton_json'])['bones']
                    for r in read_manifest(ROOT, 'monsters')['items']}

    def test_biped_authored_names_and_lower_separation(self):
        for identity in ('toad_01', 'wooden_guardian'):
            with self.subTest(identity=identity):
                parents, upper, bridge = upper_mask(self.rigs[identity])
                self.assertEqual(bridge, 'Bip01 Spine1')
                self.assertEqual(parents[bridge], 'Bip01 Spine')
                self.assertNotIn(parents[bridge], upper)
                self.assertTrue(any('hand' in name.lower() for name in upper))
                self.assertTrue(any('head' in name.lower() for name in upper))
                self.assertFalse(any('foot' in name.lower() or 'thigh' in name.lower() for name in upper))
                self.assertTrue(set(upper).issubset(parents))

    def test_invalid_ancestry_never_classified_as_unsupported(self):
        for bones in ([{'name': 'spine', 'parent': 'spine'}],
                      [{'name': 'spine', 'parent': 'missing'}],
                      [{'name': 'spine'}, {'name': 'spine'}]):
            with self.assertRaises(ValueError) as error:
                upper_mask(bones)
            self.assertNotIsInstance(error.exception, UnsupportedUpperBodyTopology)
        with self.assertRaises(UnsupportedUpperBodyTopology):
            upper_mask(self.rigs['wolf_01'])
        # Even with a recognized bridge, legs in its subtree are forbidden.
        with self.assertRaises(UnsupportedUpperBodyTopology):
            upper_mask([{'name':'Bip01 Spine'}, {'name':'Bip01 Spine1','parent':'Bip01 Spine'},
                        {'name':'Bip01 Foot','parent':'Bip01 Spine1'}])

    def test_real_catalog_preserves_supported_targets_and_reports_wolf(self):
        plan = inventory(ROOT, allow_incomplete=True)
        jobs, exclusions = plan_jobs(ROOT)
        self.assertEqual(len(jobs), len({j['jobId'] for j in jobs}))
        key = lambda row: (row['kind'], row['identity'], row['bindingId'])
        planned = {key(p) for j in jobs for p in j['profiles']}
        excluded = {key(e) for e in exclusions}
        self.assertTrue({key(t) for t in plan['targets']} <= planned | excluded)
        self.assertTrue({key(e) for e in plan['excludedSources']} <= excluded)
        for identity in ('toad_01', 'wooden_guardian'):
            rows = [j for j in jobs if j['identity'] == identity]
            self.assertEqual({p['locomotionSlot'] for j in rows for p in j['profiles']}, {'run', 'walk'})
            self.assertTrue(all(p['bridge'] == 'Bip01 Spine1' for j in rows for p in j['profiles']))
        self.assertFalse(any(j['identity'] == 'wolf_01' for j in jobs))
        self.assertTrue(any(r['identity'] == 'wolf_01' and r['reason'] == 'UNSUPPORTED_UPPER_BODY_TOPOLOGY'
                            for r in exclusions))
        self.assertTrue(any(r['identity'] == 'mandragora' and r['reason'] == 'SOURCE_NOT_CURRENT'
                            for r in exclusions))
        self.assertTrue(any(t['identity'] == 'human_male' for t in plan['targets']))
        self.assertTrue(any(t['identity'] == 'guard_02' for t in plan['targets']))

    def test_real_claim_status_and_no_unverified_runtime_activation(self):
        # Use the actual manifests and policies, with isolated registry output.
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            shutil.copytree(ROOT / 'assets/manifests', root / 'assets/manifests')
            shutil.copytree(ROOT / 'system/tools/native_animation_layers', root / 'system/tools/native_animation_layers')
            for p in map(Path, ('src/client/actor/ActorSkeletonMap.luau',
                                'src/client/actor/ActorLowerBodyPose.luau',
                                'system/studio-plugin/modules/StudioCommonLowerTrial.luau',
                                'src/shared/animation/PlayerBridgePose.luau')):
                (root / p).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / p, root / p)
            (root / 'src/shared/animation').mkdir(parents=True, exist_ok=True)
            create = Mock()
            config = {'creatorType':'user', 'creatorId':'123', 'configured':True}
            service = NativeLayerCatalog(root, create=create)
            deps = {'native_layers':service, 'publication_config':lambda:config}
            claim = lambda: route('/api/animations/native-layers/claim', lambda:{'workerProtocol':3}, deps)
            self.assertEqual(claim(), (200, {'job':None}))
            status = service.configure({'enabled':True}, config)
            self.assertTrue(any(r['identity']=='wolf_01' for r in status['excluded']))
            code, payload = claim()
            self.assertEqual(code, 200)
            self.assertNotEqual(payload['job']['identity'], 'wolf_01')
            self.assertEqual(claim(), (200, {'job':None}))
            self.assertTrue(service.release({'lease':payload['lease']}, config)['released'])
            for p in (root / 'src/shared/animation').glob('Native*Registry.luau'):
                self.assertNotIn('wolf_01', p.read_text())
                self.assertNotIn('toad_01', p.read_text())
            create.assert_not_called()

    def test_malformed_monster_is_not_silently_excluded(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'assets/manifests').mkdir(parents=True)
            for name in ('character-archetypes','monsters','npcs','character-animations','monster-animations','npc-animations'):
                shutil.copy2(ROOT / 'assets/manifests' / (name+'.json'), root / 'assets/manifests' / (name+'.json'))
            shutil.copytree(ROOT / 'system/tools/native_animation_layers', root / 'system/tools/native_animation_layers')
            path = root / 'assets/manifests/monsters.json'
            data = json.loads(path.read_text(encoding='utf-8'))
            wolf = next(r for r in data['items'] if r['slug']=='wolf_01')
            skeleton = json.loads(wolf['skeleton_json'])
            skeleton['bones'][0]['parent'] = 'nonexistent'
            wolf['skeleton_json'] = json.dumps(skeleton)
            path.write_text(json.dumps(data), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'invalid skeleton ancestry'):
                inventory(root, allow_incomplete=True)


if __name__ == '__main__':
    unittest.main()
