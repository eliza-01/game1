"""Candidate authoring inventory; actual Roblox/pose equivalence NOT_RUN."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/tools'))
from native_layer_batch import inventory, command


class NativeLayerBatch(unittest.TestCase):
    def fixture(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        (root / 'assets/manifests').mkdir(parents=True)
        for name in ('character-archetypes', 'monsters', 'npcs', 'character-animations', 'monster-animations', 'npc-animations'):
            shutil.copy2(ROOT / 'assets/manifests' / (name + '.json'), root / 'assets/manifests' / (name + '.json'))
        shutil.copytree(ROOT / 'system/tools/native_animation_layers', root / 'system/tools/native_animation_layers')
        return root

    def change(self, root, name, callback):
        path = root / 'assets/manifests' / (name + '.json')
        data = json.loads(path.read_text(encoding='utf-8'))
        callback(data)
        path.write_text(json.dumps(data), encoding='utf-8')

    def test_registered_consumers_and_reused_guard(self):
        plan = inventory()
        self.assertFalse(plan['publicationAllowed'])
        self.assertEqual(plan['nativeGate'], 'NOT_RUN')
        self.assertEqual(plan, inventory())
        targets = plan['targets']
        self.assertEqual(len({(t['kind'], t['identity'], t['bindingId']) for t in targets}), len(targets))
        by_key = {c['key']: c for c in plan['candidates']}
        for t in targets:
            c = by_key[t['key']]
            self.assertIn({k:v for k,v in t.items() if k != 'key'}, c['consumers'])
            self.assertEqual(c['skeletonSignature'], plan['masks'][c['maskId']]['skeletonSignature'])
        guards = [t for t in targets if t['identity'] in ('guard_01', 'guard_02')]
        if len(guards) == 2:
            a, b = [by_key[t['key']] for t in guards]
            if a['source']['assetId'] == b['source']['assetId'] and a['skeletonSignature'] != b['skeletonSignature']:
                self.assertNotEqual(a['key'], b['key'])
        self.assertTrue(all(t['scope'] != 'social' for t in targets))
        for t in guards:
            self.assertEqual(by_key[t['key']]['sourceCarrier'], 'helmet_guard.armature')
            self.assertTrue(by_key[t['key']]['allowSyntheticRoot'])

    def test_source_carrier_identity_changes_only_dependent_candidates(self):
        root = self.fixture()
        before = {c['key'] for c in inventory(root)['candidates']}
        def edit(d):
            rig = d['items'][0]
            skeleton = json.loads(rig['skeleton_json'])
            skeleton['armature'] = 'new_source_carrier'
            rig['skeleton_json'] = json.dumps(skeleton)
        self.change(root, 'monsters', edit)
        after = {c['key'] for c in inventory(root)['candidates']}
        self.assertEqual(len(before - after), 1)
        self.assertEqual(len(after - before), 1)

    def test_stale_publication_is_rejected(self):
        root = self.fixture()
        self.change(root, 'monster-animations', lambda d: d['clips'][0].update(published_sha256='stale'))
        with self.assertRaises(ValueError): inventory(root)

    def test_target_skeleton_mismatch_rejected(self):
        root = self.fixture()
        self.change(root, 'npc-animations', lambda d: d['profiles'][0].update(skeleton_signature='stale'))
        with self.assertRaisesRegex(ValueError, 'skeleton/profile mismatch'): inventory(root)

    def test_source_revision_changes_only_its_derived_key(self):
        root = self.fixture()
        before = {c['key'] for c in inventory(root)['candidates']}
        self.change(root, 'monster-animations', lambda d: d['clips'][0].update(revision='999'))
        after = {c['key'] for c in inventory(root)['candidates']}
        self.assertEqual(len(before - after), 1)
        self.assertEqual(len(after - before), 1)

    def test_same_source_same_rig_is_deduplicated(self):
        root = self.fixture()
        before = inventory(root)
        def add(d):
            binding = dict(next(b for b in d['bindings'] if b['slot']=='attack'))
            binding.update(id='test-reused-binding', variant=998)
            d['bindings'].append(binding)
        self.change(root, 'character-animations', add)
        after = inventory(root)
        self.assertEqual(len(after['targets']), len(before['targets'])+1)
        self.assertEqual(len(after['candidates']), len(before['candidates']))

    def test_shared_binding_is_target_specific(self):
        root = self.fixture()
        def add(d):
            b = next(b for b in d['bindings'] if b['slot']=='attack' and b['characterId']=='human_male')
            clip = next(c for c in d['clips'] if c['id']==b['clipId'])
            d['shared'].append(dict(family='human', scope=b['scope'], weaponSet=b['weaponSet'],
                                    slot=b['slot'], variant=b['variant'], sourceBindingId=b['id'],
                                    assetId=clip['assetId'], status='PUBLISHED'))
        self.change(root, 'character-animations', add)
        plan = inventory(root)
        rows = [c for c in plan['candidates'] if c['source']['clipId']=='human_male__weapon__1hs__attack__01']
        self.assertEqual(len(rows), 2)
        self.assertNotEqual(rows[0]['skeletonSignature'], rows[1]['skeletonSignature'])
        self.change(root, 'character-animations', lambda d: d['shared'][-1].update(assetId='123'))
        with self.assertRaisesRegex(ValueError, 'stale shared attack'): inventory(root)

    def test_compiler_change_invalidates_all_candidates(self):
        root = self.fixture()
        before = {c['key'] for c in inventory(root)['candidates']}
        path = root / 'system/tools/native_animation_layers/ClipCompiler.lua'
        path.write_bytes(path.read_bytes().replace(b'\r\n', b'\n').replace(b'\n', b'\r\n'))
        self.assertEqual(before, {c['key'] for c in inventory(root)['candidates']})
        with path.open('ab') as out: out.write(b'\n-- changed compiler')
        self.assertFalse(before & {c['key'] for c in inventory(root)['candidates']})

    def test_command_and_atomic_staging_mock(self):
        script = command()
        self.assertIn('not RunService:IsRunning()', script)
        self.assertIn('Compiler.UpperBody(original, mask.parents', script)
        self.assertIn('staged:Destroy()', script)
        self.assertNotIn('FireServer(', script)
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_batch_m684.lua'], cwd=ROOT, check=True, timeout=15)


if __name__ == '__main__': unittest.main()
