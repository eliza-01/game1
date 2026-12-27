"""Runtime Build removes Studio editor clips, not published animation assets."""
import base64
import json
from pathlib import Path
import struct
import tempfile
import unittest
from xml.etree import ElementTree as ET
from test_location_runtime_build import fixture, ROOT, RuntimePlaceBuilder
from services.runtime_animation_authoring import strip, SAVES, DRAFT


def item(parent, cls, name, ref, target=None):
    node = ET.SubElement(parent, 'Item', {'class': cls, 'referent': ref})
    props = ET.SubElement(node, 'Properties')
    ET.SubElement(props, 'string', name='Name').text = name
    if target is not None:
        ET.SubElement(props, 'Ref', name='Value').text = target
    return node


def fixture_animation(path):
    tree = ET.parse(path)
    root = tree.getroot()
    storage = item(root, 'ServerStorage', 'ServerStorage', 'SS')
    wolf = item(storage, 'Model', 'wolf_01', 'WOLF')
    link = item(wolf, 'ObjectValue', 'AnimSaves', 'EDITOR', 'SAVEWOLF')
    anim = item(wolf, 'Animation', 'PublishedRun', 'PUBLISHED')
    ET.SubElement(anim.find('Properties'), 'Content', name='AnimationId').text = 'rbxassetid://12345'
    saves = item(storage, 'Model', SAVES, 'SAVES')
    saved = item(saves, 'ObjectValue', 'wolf_01', 'SAVEWOLF', 'WOLF')
    clip = item(saved, 'KeyframeSequence', 'Run', 'CLIP')
    frame = item(clip, 'Keyframe', 'Frame', 'FRAME')
    item(frame, 'Pose', 'Spine', 'POSE')
    draft = item(storage, 'Folder', DRAFT, 'DRAFT')
    def key(n):
        return struct.pack('<I', len(n)) + n
    marker = struct.pack('<I',2) + key(b'MigrationApproved') + b'\x03\x00' + key(b'Status') + b'\x02' + key(b'AUTHORING_DRAFT_ONLY')
    ET.SubElement(draft.find('Properties'), 'BinaryString', name='AttributesSerialize').text = base64.b64encode(marker).decode()
    item(draft, 'Folder', 'Layers', 'LAYERS')
    # Same names outside direct ServerStorage are not removed.
    item(wolf, 'Folder', SAVES, 'UNMANAGED')
    tree.write(path, encoding='utf-8', xml_declaration=True)
    return tree, storage, wolf, saves, draft, link


class RuntimeAnimationAuthoringTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.source, self.rows = fixture(self.root)
        self.tree, self.storage, self.wolf, self.saves, self.draft, self.link = fixture_animation(self.source)

    def test_build_keeps_source_backup_and_published_asset(self):
        source = self.source.read_bytes()
        builder = RuntimePlaceBuilder(self.root)
        meta = builder.inspect(self.rows)
        self.assertEqual(meta['animationAuthoringToStrip'], {'byRoot': {SAVES:5, DRAFT:2}, 'editorLinks':1, 'instances':8})
        result = builder.prepare(self.rows, expected_sha=meta['sourceSha256'],snapshot_id=7,catalog_digest='test')
        self.assertEqual(source, self.source.read_bytes())
        self.assertEqual(source, Path(result['backupPath']).read_bytes())
        self.assertEqual(result['removedAnimationAuthoring'], meta['animationAuthoringToStrip'])
        runtime = ET.parse(result['runtimePath'])
        refs = {n.get('referent') for n in runtime.iter('Item')}
        self.assertFalse(refs & {'SAVES','SAVEWOLF','CLIP','FRAME','POSE','DRAFT','LAYERS','EDITOR'})
        self.assertTrue({'WOLF','PUBLISHED','UNMANAGED'} <= refs)
        self.assertEqual(runtime.find('.//Item[@referent="PUBLISHED"]/Properties/Content').text,'rbxassetid://12345')
        self.assertEqual(json.loads(Path(result['reportPath']).read_text())['removedAnimationAuthoring']['instances'],8)
        self.assertLess(result['runtimeBytes'], result['sourceBytes'] + 10000)

    def test_invalid_root_or_unknown_class_does_not_remove_anything(self):
        item(self.saves, 'Script', 'GameLogic', 'BAD')
        before = ET.tostring(self.tree.getroot())
        with self.assertRaisesRegex(ValueError,'unexpected class'):
            strip(self.tree)
        self.assertEqual(before, ET.tostring(self.tree.getroot()))

    def test_draft_marker_required(self):
        self.draft.find('./Properties/BinaryString').text = ''
        with self.assertRaisesRegex(ValueError,'authoring-only draft marker'):
            strip(self.tree)

    def test_gameplay_reference_blocks_removal(self):
        item(self.wolf, 'ObjectValue','GameplayClip','OTHER','CLIP')
        with self.assertRaisesRegex(ValueError,'external reference'):
            strip(self.tree)

    def test_lookalike_editor_link_is_not_removed(self):
        self.saves.find('./Item/Properties/Ref').text = 'OTHER_MODEL'
        with self.assertRaisesRegex(ValueError,'external reference'):
            strip(self.tree)

    def test_reference_to_editor_link_blocks_removal(self):
        item(self.wolf,'ObjectValue','GameplayLink','OTHER','EDITOR')
        with self.assertRaisesRegex(ValueError,'external reference to an editor link'):
            strip(self.tree)

    def test_duplicate_root_blocks_removal(self):
        item(self.storage,'Model',SAVES,'SAVES2')
        with self.assertRaisesRegex(ValueError,'duplicate'):
            strip(self.tree)

    def test_repeated_strip_noop(self):
        refs, stats = strip(self.tree)
        self.assertEqual(len(refs),8)
        self.assertEqual(strip(self.tree), (set(), {'byRoot':{},'editorLinks':0,'instances':0}))
