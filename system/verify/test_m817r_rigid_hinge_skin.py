"""M817r: fixed geometry is not nearest-bone skin on hinged props."""
from copy import deepcopy
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace as NS, ModuleType
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'system/asset-manager'
sys.path[:0] = [str(ASSETS), str(ROOT / 'system/control-center')]
from bone_weight_survival import STATIC_ROOT, has_rigid_hinge
from real_estate.rig_features import DOOR_HINGE, inspect_visual_skin, visual_weight_error
from real_estate.rig_publication_policy import publication_analysis, validate_visual_weights
from real_estate.contracts import assert_rig_survived
from test_location_carrier_skin_authoring_m261 import Groups

HINGE = 'chest_01_hinge_socket'
LOCK = 'chest_01_padlock_socket'
MATRIX = tuple(tuple(float(i == j) for j in range(4)) for i in range(4))


class Bones(list):
    def get(self, name):
        return next((b for b in self if b.name == name), None)


class Identity:
    def copy(self):
        return self


def bone(name, parent=None):
    return NS(name=name, parent=parent, head_local=(0., 0., 0.), tail_local=(0., 1., 0.),
              matrix_local=MATRIX, use_deform=True)


def mesh(name, rig, weights):
    result = NS(name=name, type='MESH', parent=rig, parent_type='OBJECT',
                modifiers=[NS(type='ARMATURE', object=rig)], matrix_world=Identity(),
                data=NS(vertices=[NS(index=i, groups=[]) for i in range(len(weights))]))
    result.vertex_groups = Groups(result)
    for i, row in enumerate(weights):
        for name, value in row.items():
            group = result.vertex_groups.get(name) or result.vertex_groups.new(name)
            group.add([i], value, 'REPLACE')
    return result


def weights(mesh):
    names = {g.index:g.name for g in mesh.vertex_groups}
    return [{names[g.group]:g.weight for g in v.groups if g.weight > 0}
            for v in mesh.data.vertices]


def load(name, bpy=None, **modules):
    spec = importlib.util.spec_from_file_location('m817r_'+name, ASSETS/(name+'.py'))
    mod = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, {'bpy':bpy or ModuleType('bpy'), **modules}):
        spec.loader.exec_module(mod)
    return mod


class RigidHingeSkin(unittest.TestCase):
    def setUp(self):
        self.pub = load('model_publication')
        self.rig = NS(name='chest_armature', type='ARMATURE',
                      data=NS(bones=Bones([bone(HINGE),bone(LOCK)])))

    def test_mixed_chest_preserves_moving_weights_and_static_vertices(self):
        wood = mesh('wood',self.rig,[{HINGE:1},{HINGE:0},{},{HINGE:.5}])
        metal = mesh('metal',self.rig,[{},{}])
        original_world = metal.matrix_world
        before = self.pub.rest_snapshot(self.rig)
        with patch.object(self.pub,'_fixed_root',side_effect=lambda rig:rig.data.bones.append(bone(STATIC_ROOT))) as fixed, \
             patch.object(self.pub,'prepare_publication_weights',side_effect=AssertionError('nearest-bone planner forbidden')):
            report = self.pub.prepare_hinged_location_skin(self.rig,[wood,metal])
        fixed.assert_called_once_with(self.rig)
        self.assertEqual(weights(wood),[{HINGE:1},{STATIC_ROOT:1},{STATIC_ROOT:1},{HINGE:1}])
        self.assertEqual(weights(metal),[{},{}])
        self.assertIsNone(metal.parent)
        self.assertEqual(metal.modifiers,[])
        self.assertIs(metal.matrix_world,original_world)
        self.assertEqual(report['staticMeshes'],['metal'])
        self.assertEqual(report['stationaryVertices'],2)
        self.assertEqual(report['patchedBoneCount'],0)
        self.assertEqual({k:v for k,v in self.pub.rest_snapshot(self.rig).items() if k != STATIC_ROOT},before)
        # Existing rig_carrier owns coverage of all bones, including unused sockets.
        carrier = mesh('rig_carrier',self.rig,[{HINGE:1},{LOCK:1},{STATIC_ROOT:1}])
        self.pub.assert_skin_complete(self.rig,[wood,carrier])
        self.assertEqual(weights(wood)[0],{HINGE:1})

    def test_no_extra_bone_when_all_moving_or_all_static(self):
        moving = mesh('lid',self.rig,[{HINGE:1},{HINGE:1}])
        body = mesh('body',self.rig,[{},{}])
        with patch.object(self.pub,'_fixed_root',side_effect=AssertionError('no mixed skin')):
            report = self.pub.prepare_hinged_location_skin(self.rig,[moving,body])
        self.assertEqual(report['staticMeshes'],['body'])
        self.assertIsNone(report['staticRoot'])
        self.assertEqual(len(self.rig.data.bones),2)

    def test_reserved_group_and_existing_carrier_fail_closed(self):
        mixed = mesh('wood',self.rig,[{HINGE:1},{}])
        with self.assertRaisesRegex(ValueError,'original FBX without rig_carrier'):
            self.pub.prepare_hinged_location_skin(self.rig,[mixed],has_carrier=True)
        mixed.vertex_groups.new(STATIC_ROOT)
        with self.assertRaisesRegex(ValueError,'reserved'):
            self.pub.prepare_hinged_location_skin(self.rig,[mixed])
        self.assertEqual(weights(mixed),[{HINGE:1},{}])

    def test_shared_export_validator_refuses_stationary_blend_and_moving_parent(self):
        fixed = bone(STATIC_ROOT)
        self.rig.data.bones.append(fixed)
        body = mesh('wood',self.rig,[{STATIC_ROOT:.5,HINGE:.5},{LOCK:1}])
        with self.assertRaisesRegex(ValueError,'blends fixed and moving'):
            self.pub.assert_skin_complete(self.rig,[body])
        body = mesh('wood',self.rig,[{STATIC_ROOT:1},{HINGE:1},{LOCK:1}])
        fixed.parent = self.rig.data.bones[0]
        with self.assertRaisesRegex(ValueError,'independent root'):
            self.pub.assert_skin_complete(self.rig,[body])

    def test_house_door_rejects_mixed_skin_but_accepts_separate_fixed_hinge(self):
        door = mesh('door',self.rig,[{DOOR_HINGE:1},{DOOR_HINGE:0},{}])
        bones = [{'name':DOOR_HINGE,'parent':''},{'name':'chest_01_socket','parent':''}]
        record = {'name':'door','bones':bones,'armature':'house_armature', 'influencedBones':[DOOR_HINGE]}
        inspect_visual_skin(door,record)
        self.assertEqual(record['doorSkin']['unweightedVertices'],2)
        self.assertIn('DoorAssembly',visual_weight_error(record))
        analysis = {'houseArmatureBones':bones,'meshes':[record]}
        with self.assertRaisesRegex(ValueError,'separate stationary geometry'):
            validate_visual_weights(publication_analysis(analysis))
        record['doorSkin']['unweightedVertices'] = 0
        fixed = {'name':'door_hardware_static','bones':bones,'armature':'house_armature','influencedBones':[]}
        analysis['meshes'].append(fixed)
        result = publication_analysis(analysis)
        validate_visual_weights(result)
        self.assertEqual(result['meshes'][1]['publicationBones'],[])
        self.assertEqual([b['name'] for b in result['meshes'][0]['publicationBones']],[DOOR_HINGE])
        bad = {'meshes':[dict(record,doorSkin={'unweightedVertices':1})]}
        with self.assertRaisesRegex(ValueError,'staged door'):
            assert_rig_survived(result,bad,'door')

    def test_scope_and_entrypoints(self):
        self.assertTrue(has_rigid_hinge([HINGE,LOCK]))
        self.assertFalse(has_rigid_hinge(['root','tree_bone']))
        for path in ('analyze_real_estate_fbx.py','prepare_real_estate_publication_fbx.py'):
            self.assertIn('inspect_visual_skin(', (ASSETS/path).read_text('utf-8'))
        text = (ASSETS/'location_rig_authoring_fbx.py').read_text('utf-8')
        self.assertLess(text.index('prepare_hinged_location_skin('),text.index('create_rig_carrier(rig)'))
        self.assertIn('else:\n        skin_report = prepare_rig(',text)


if __name__ == '__main__':
    unittest.main()
