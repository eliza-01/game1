"""M817l: shutters use the existing independent Real Estate FBX pipeline."""
from copy import deepcopy
from pathlib import Path
from types import SimpleNamespace as NS
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from real_estate.rig_features import (is_shutter_hinge, visual_weight_error,
    inspect_shutter_skin, assert_shutter_revision, bone_role)
from real_estate.rig_publication_policy import publication_analysis, validate_visual_weights
from real_estate.contracts import warnings_for_analysis, assert_rig_survived
from real_estate.store import RealEstateStore
from real_estate.studio_sync import RealEstateStudioSync
from real_estate import fbx

SHUTTERS = [f'window_{window:02d}_shutter_{side:02d}_socket'
            for window in (1, 2) for side in (1, 2)]
STATIC = ['chest_01_socket', 'house_floor_01_spawn_socket']
DOOR = 'door_01_hinge_socket'
PADLOCK = 'door_01_padlock_01_outside_socket'
SKIN = {'unweightedVertices': 0, 'blendedVertices': 0}


def report():
    bones = [{'name': name, 'parent': DOOR if name == PADLOCK else '',
              'matrixLocal': [float(i % 5 == 0) for i in range(16)]}
             for name in STATIC + [DOOR, PADLOCK] + SHUTTERS]
    def mesh(name, influences):
        return {'name': name, 'vertices': 12, 'armature': 'house_armature',
                'bones': deepcopy(bones), 'influencedBones': influences}
    windows = mesh('windows', SHUTTERS[:])
    windows['shutterSkin'] = SKIN.copy()
    return {'houseArmatureBones': bones, 'meshes': [mesh('frame', []),
            mesh('door', [DOOR]), windows]}


def staged(policy, part):
    bones = (policy['carrierBones'] if part == 'rig_carrier' else
             next(m for m in policy['meshes'] if m['name'] == part)['publicationBones'])
    return {'meshes': [{'name': part, 'armature': 'house_armature' if bones else '',
                       'bones': deepcopy(bones), 'influencedBones': [b['name'] for b in bones],
                       **({'shutterSkin': SKIN.copy()} if part == 'windows' else {})}]}


class ShutterPublication(unittest.TestCase):
    def test_exact_names_and_independent_ownership(self):
        policy = publication_analysis(report())
        self.assertEqual(publication_analysis(policy), policy)
        validate_visual_weights(policy)
        self.assertEqual(warnings_for_analysis(policy), [])
        self.assertEqual([b['name'] for b in policy['carrierBones']], STATIC)
        parts = {m['name']: [b['name'] for b in m['publicationBones']] for m in policy['meshes']}
        self.assertEqual(parts, {'frame': [], 'door': [DOOR, PADLOCK], 'windows': SHUTTERS})
        for name in SHUTTERS + ['window_99_shutter_02_socket']:
            self.assertTrue(is_shutter_hinge(name))
            self.assertEqual(bone_role('windows', name), 'hinge')
        for name in ['window_00_shutter_01_socket', 'window_1_shutter_01_socket',
                     'window_01_shutter_03_socket', 'window_01_socket', 'chest_01_socket']:
            self.assertFalse(is_shutter_hinge(name))

    def test_invalid_visual_weights_remain_blocked(self):
        for wrong in (STATIC[0], DOOR, 'window_01_shutter_03_socket'):
            source = report()
            source['meshes'][-1]['influencedBones'].append(wrong)
            self.assertIn(wrong, visual_weight_error(source['meshes'][-1]))
            with self.assertRaises(ValueError):
                validate_visual_weights(source)
        for changes in ({'unweightedVertices': 3}, {'blendedVertices': 2}):
            source = report()
            source['meshes'][-1]['shutterSkin'].update(changes)
            self.assertTrue(warnings_for_analysis(source))
            with self.assertRaisesRegex(ValueError, 'separate the stationary frame'):
                validate_visual_weights(source)
        source = report()
        source['meshes'][-1]['bones'][-1]['parent'] = SHUTTERS[0]
        with self.assertRaisesRegex(ValueError, 'independent root bone'):
            validate_visual_weights(source)

    def test_vertex_groups_are_checked_before_generic_skin_survival(self):
        mesh = NS(vertex_groups=[NS(index=i, name=n) for i,n in enumerate(SHUTTERS)],
                  data=NS(vertices=[NS(groups=[NS(group=0, weight=1)]),
                      NS(groups=[]), NS(groups=[NS(group=1, weight=.5), NS(group=2, weight=.5)])]))
        self.assertEqual(inspect_shutter_skin(mesh, set(SHUTTERS)),
                         {'unweightedVertices': 1, 'blendedVertices': 1})
        mesh.data.vertices = [NS(groups=[NS(group=i, weight=1)]) for i in range(4)]
        self.assertEqual(inspect_shutter_skin(mesh, set(SHUTTERS)), SKIN)

    def test_duplicate_owners_and_scoped_partition_changes_rejected(self):
        source = report()
        other = deepcopy(source['meshes'][-1]); other['name'] = 'metal'
        source['meshes'].append(other)
        with self.assertRaisesRegex(ValueError, 'already weighted'):
            validate_visual_weights(source)
        old = report()['meshes'][-1]
        assert_shutter_revision(old, deepcopy(old))
        with self.assertRaisesRegex(ValueError, 'complete house FBX'):
            assert_shutter_revision(old, {**old, 'influencedBones': []})

    def test_scoped_shutter_source_does_not_need_its_own_carrier(self):
        source = report()
        mesh = source['meshes'][-1]
        mesh['bones'] = [b for b in mesh['bones'] if b['name'] in SHUTTERS]
        source = {'houseArmatureBones': mesh['bones'], 'meshes': [mesh]}
        policy = publication_analysis(source)
        self.assertEqual(policy['carrierBones'], [])
        validate_visual_weights(policy, require_carrier=False)
        with self.assertRaisesRegex(ValueError, 'static socket'):
            validate_visual_weights(policy)

    def test_prepared_manifest_and_roundtrip_guard(self):
        policy = publication_analysis(report())
        for part in ('rig_carrier', 'frame', 'door', 'windows'):
            assert_rig_survived(policy, staged(policy, part), part)
        invalid = staged(policy, 'windows')
        invalid['meshes'][0]['shutterSkin']['blendedVertices'] = 1
        with self.assertRaisesRegex(ValueError, 'multi-bone'):
            assert_rig_survived(policy, invalid, 'windows')
        invalid = staged(policy, 'windows')
        invalid['meshes'][0]['bones'].pop()
        with self.assertRaises(ValueError):
            assert_rig_survived(policy, invalid, 'windows')
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            def run(_, script, args, *, report_path):
                if script.startswith('prepare'):
                    parts = ['rig_carrier', 'frame', 'door', 'windows']
                    for part in parts:
                        (args[1]/f'{part}.fbx').write_bytes(b'fake')
                    return {'schemaVersion': 3, 'rigAssets': {p:f'{p}.fbx' for p in parts}}
                return staged(policy, args[-1])
            with patch.object(fbx, '_run', side_effect=run):
                fbx.prepare_publication(root, root/'source.fbx', root/'stage', policy, {})

    def test_store_publication_and_sync_keep_shutters_out_of_door_assembly(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root/'house_level2_01.fbx'; source.write_bytes(b'fake source')
            store = RealEstateStore(root)
            with patch('real_estate.store.inspect', return_value=report()):
                row = store.register({'sourcePath': str(source), 'houseType': 'house',
                                      'level': 2, 'variant': '01', 'textures': {}, 'textureReferences': {}})
            def prepare(_, __, target, expected, ___, **kw):
                validate_visual_weights(expected)
                target.mkdir(parents=True, exist_ok=True)
                for part in ('rig_carrier', 'frame', 'door', 'windows'):
                    (target/f'{part}.fbx').write_bytes(b'fake')
            ids = {'rig_carrier': 1, 'frame': 2, 'door': 3, 'windows': 4}
            credentials = {'creatorType':'User','creatorId':1,'apiKey':'fake'}
            with patch('real_estate.store.prepare_publication', side_effect=prepare), \
                 patch('real_estate.store.create_model_asset', side_effect=lambda file, **k:Path(file).stem), \
                 patch('real_estate.store.wait_for_operation', side_effect=lambda op, **k:NS(asset_id=ids[op],moderation_state='APPROVED')):
                row = store.publish(row['slug'], credentials, scope='model')
            self.assertEqual(row['status'], 'PUBLISHED')
            captured = {}
            def load(*a, **k):
                captured.update(k['metadata'])
                return {'realEstateStats':{'bonesValidated':True,'rigsValidated':4,
                                            'texturesApplied':0,'placedSyncVersion':4}}
            RealEstateStudioSync(store, load).sync(row['slug'])
            self.assertEqual(captured['doorParts'], {'door': True})
            self.assertEqual(captured['expectedCarrierBones'], STATIC)
            self.assertEqual(captured['expectedMeshes']['windows'], SHUTTERS)
            self.assertEqual(captured['expectedMeshes']['frame'], [])


if __name__ == '__main__':
    unittest.main()
