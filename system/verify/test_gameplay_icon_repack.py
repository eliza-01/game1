"""Stage and exercise the real grouped gameplay icon package without live writes."""
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import gameplay_icon_library as library, gameplay_icon_repack as repack
from services.gameplay_icon_runtime import export, runtime_image_id, standalone_controls
from services.texture_atlas_registry import AtlasRegistry


class GameplayIconRepack(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.folder = library.folder(self.root)
        shutil.copytree(library.folder(ROOT), self.folder)
        (self.root / '.control-center').mkdir()
        self.registry = AtlasRegistry(self.root)
        self.plan = json.loads((self.folder / repack.MANIFEST).read_text(encoding='utf-8'))
        self.new = frozenset(self.plan['families'].values())
        self.original = [name for name in library.names(self.root) if name not in self.new]
        for index, name in enumerate(self.original, 1):
            self.record(name, str(10001 + index))
        export(self.registry)
        self.projection = self.root / 'src/client/HudIconArt.luau'

    def record(self, name, asset, moderation='Approved'):
        row = self.registry.register_file(str(self.folder / (name + '.png')))
        with self.registry.connect() as db:
            db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=?,moderation_state=? WHERE id=?',
                       (asset, row['source_sha256'], moderation, row['id']))
        return row

    def state(self):
        return library.overview(self.registry)

    def apply(self, receipt=None):
        data = self.state() if receipt is None else receipt
        return library.save(self.registry, {'revision': data['revision'], 'repackRevision': data['repack']['planRevision']})

    def test_grouped_dry_run_and_complete_approved_switch(self):
        before = (self.folder/library.CONFIG).read_bytes(), self.projection.read_bytes()
        data = self.state()
        keys = [key for group in data['controlGroups'] for key in group['keys']]
        self.assertEqual(len(keys), len(set(keys)))
        self.assertEqual(set(keys), set(library.DEFAULTS))
        self.assertEqual(sum(map(len, self.plan['moves'].values())), 96)
        self.assertEqual(data['repack']['assignmentCount'], 90)
        self.assertIsNone(self.registry.binding('interface', 'gameplay:' + next(iter(self.new))))
        self.assertEqual(standalone_controls(self.registry), frozenset())
        self.assertFalse(data['repack']['ready'])
        with self.assertRaisesRegex(ValueError, 'current and approved'):
            self.apply(data)
        for index, name in enumerate(sorted(self.new)):
            self.record(name, str(20001 + index), moderation='Pending' if index == 2 else 'Approved')
        pending = self.state()
        self.assertFalse(pending['repack']['ready'])
        with self.assertRaisesRegex(ValueError, 'current and approved'):
            self.apply(pending)
        name = self.plan['families']['hud']
        ref = self.plan['candidateAssignments']['FrameBadge']
        self.assertEqual(ref['atlas'], name)
        with self.assertRaisesRegex(ValueError, 'complete icon set'):
            library.save(self.registry, {'revision': pending['revision'], 'assignments': {'FrameBadge': ref}})
        self.assertEqual(((self.folder/library.CONFIG).read_bytes(), self.projection.read_bytes()), before)

        with self.registry.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET moderation_state='Approved' WHERE moderation_state='Pending'")
        reviewed = self.state()
        self.assertTrue(reviewed['repack']['ready'])
        with self.assertRaisesRegex(ValueError, 'draft changed'):
            self.apply(pending)
        # Re-registering the same pixels under a different image identifier
        # changes the receipt even though source digest and moderation agree.
        self.record(name, '20010')
        with self.assertRaisesRegex(ValueError, 'draft changed'):
            self.apply(reviewed)
        reviewed = self.state()
        self.assertTrue(reviewed['repack']['ready'])
        with patch('services.texture_atlas_registry.create_image_asset') as cloud_upload:
            result = self.apply(reviewed)
            cloud_upload.assert_not_called()
        self.assertEqual(result['assignments'], self.plan['candidateAssignments'])
        candidates = result['assignments']
        self.assertGreater(len(candidates), len(data['assignments']))
        self.assertEqual({value['atlas'] for value in candidates.values()}, self.new)
        self.assertFalse(result['repack']['changed'])
        projected = self.projection.read_text(encoding='utf-8')
        self.assertIn('art.StandaloneBindings', projected)
        self.assertIn('["Aim"] = true', projected)
        standalone = standalone_controls(self.registry)
        for key in ('Aim', 'HotbarPage', 'Settings'):
            self.assertIn(key, standalone)
        self.assertNotIn('FrameBadge', standalone)
        self.assertIn('Jump', standalone)
        self.assertNotIn('Coins', standalone)
        for name in self.new:
            self.assertIsNotNone(self.registry.binding('interface', 'gameplay:' + name))
        self.assertEqual(runtime_image_id(self.root), '10002')

    def test_current_custom_choice_is_not_overwritten_by_stale_receipt(self):
        current = library.assignments(self.root)
        data = self.state()
        current['Attack'] = {'atlas': library.GAMEPLAY_ATLAS, 'sprite': 'badge.bow'}
        for name in self.new:
            self.record(name, str(30001 + sorted(self.new).index(name)))
        refs, plan = repack._build(self.registry, self.plan, current)
        self.assertNotEqual(refs['Attack'], self.plan['candidateAssignments']['Attack'])
        self.assertEqual(refs['Attack'], self.plan['moves'][library.GAMEPLAY_ATLAS]['badge.bow'])
        self.assertNotEqual(plan['planRevision'], data['repack']['planRevision'])

    def test_source_mismatch_fails_closed(self):
        for index, name in enumerate(sorted(self.new)):
            self.record(name, str(40001 + index))
        data = self.state()
        name = self.plan['families']['hud']
        payload = self.folder / (name+'.png')
        self.assertEqual(hashlib.sha256(payload.read_bytes()).hexdigest(), self.plan['sha256'][name])
        with payload.open('ab') as stream:
            stream.write(b'changed source')
        self.assertFalse(self.state()['repack']['ready'])
        self.assertIn('bytes changed', self.state()['repack']['error'])
        with self.assertRaisesRegex(ValueError, 'bytes changed'):
            self.apply(data)
