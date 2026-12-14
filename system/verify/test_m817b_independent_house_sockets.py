"""M817b: unweighted house geometry and a separate authored socket rig."""
import json
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
from types import SimpleNamespace as NS
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from real_estate import fbx
from real_estate.contracts import validate_analysis, warnings_for_analysis
from real_estate.rig_publication_policy import publication_analysis, validate_visual_weights
from real_estate.store import RealEstateStore
from real_estate.studio_sync import RealEstateStudioSync

NAMES = ['chest_01_socket', 'house_floor_01_spawn_socket', 'house_seat_01_socket', 'land_spawn_01_socket']
MATRIX = [[float(i == j) for j in range(4)] for i in range(4)]
BONES = [{'name': n, 'parent': '', 'matrixLocal': sum(MATRIX, [])} for n in NAMES]


def static_mesh():
    return {'name': 'house', 'armature': '', 'bones': [], 'influencedBones': [], 'vertices': 8}


def source_report():
    return {'schemaVersion': 1, 'meshes': [static_mesh()], 'houseArmatureBones': BONES,
            'unassignedArmatures': []}


class HouseSockets(unittest.TestCase):
    def test_blender_inspection_reports_unlinked_authored_sockets(self):
        """Real entrypoint with Blender scene doubles, not an actual FBX roundtrip."""
        mesh = NS(type='MESH', name='house', modifiers=[], parent=None, vertex_groups=[],
                  data=NS(vertices=[NS(groups=[]) for _ in range(8)]))
        rig = NS(type='ARMATURE', name='house_armature', data=NS(bones=[
            NS(name=n, parent=None, matrix_local=MATRIX) for n in NAMES]))
        noop = lambda *a, **k: None
        bpy = NS(context=NS(scene=NS(objects=[mesh, rig])), ops=NS(
            object=NS(select_all=noop, delete=noop), import_scene=NS(fbx=noop)))
        with tempfile.TemporaryDirectory() as temp:
            report = Path(temp)/'report.json'
            with patch.dict(sys.modules, {'bpy': bpy,
                 'real_estate_import_rigs': NS(restore_authored_rigs=noop),
                 'model_publication': NS(assert_skin_complete=noop),
                 'real_estate_part_placement': NS(inspect_placements=noop, inspect_origin_placements=lambda *a: {})}), \
                 patch.object(sys, 'argv', ['blender', '--', 'sample.fbx', str(report)]):
                runpy.run_path(str(ROOT/'system/asset-manager/analyze_real_estate_fbx.py'))
            actual = json.loads(report.read_text(encoding='utf-8'))
        validate_analysis(actual)
        self.assertEqual(actual['houseArmatureBones'], BONES)
        self.assertEqual(actual['carrierBones'], BONES)
        self.assertEqual(actual['meshes'][0]['publicationBones'], [])
        self.assertEqual(actual['unassignedArmatures'], [])
        self.assertEqual(warnings_for_analysis(actual), [])

    def test_projection_preserves_sockets_and_rejects_missing_rig_or_weights(self):
        expected = publication_analysis(source_report())
        self.assertEqual(publication_analysis(expected), expected)
        self.assertEqual(expected['carrierBones'], BONES)
        self.assertEqual(expected['meshes'][0]['publicationBones'], [])
        with self.assertRaisesRegex(ValueError, 'house_armature'):
            validate_analysis({'meshes': [static_mesh()]})
        legacy = {'meshes': [{**static_mesh(), 'armature': 'house_armature', 'bones': BONES}]}
        projected = publication_analysis(legacy)
        projected['meshes'] = [static_mesh()]
        self.assertEqual(publication_analysis(projected)['carrierBones'], BONES)
        dirty = source_report()
        dirty['meshes'][0].update(armature='house_armature', bones=BONES, influencedBones=[NAMES[0]])
        with self.assertRaisesRegex(ValueError, NAMES[0]):
            validate_visual_weights(publication_analysis(dirty))

    def test_full_publication_validates_carrier_and_static_visual(self):
        checked = []
        missing = False
        def run(root, script, arguments, *, report_path):
            if script.startswith('prepare'):
                for name in ('rig_carrier','house'):
                    (arguments[1]/f'{name}.fbx').write_bytes(b'test')
                return {'schemaVersion': 3, 'rigAssets': {'rig_carrier':'rig_carrier.fbx','house':'house.fbx'}}
            part = arguments[-1]
            checked.append(part)
            if part == 'rig_carrier':
                bones = BONES[1:] if missing else BONES
                return {'meshes': [{'name': part, 'armature': 'house_armature', 'bones': bones,
                                    'influencedBones': [b['name'] for b in bones]}]}
            return {'meshes': [static_mesh()]}
        with tempfile.TemporaryDirectory() as temp, patch.object(fbx, '_run', side_effect=run):
            root = Path(temp)
            expected = publication_analysis(source_report())
            fbx.prepare_publication(root, root/'source.fbx', root/'stage', expected, {})
            self.assertEqual(checked, ['rig_carrier','house'])
            missing = True
            with self.assertRaisesRegex(ValueError, 'changed bone names'):
                fbx.prepare_publication(root, root/'source.fbx', root/'stage', expected, {})

    def test_registry_export_static_revision_and_sync_metadata(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root/'house_level1_01.fbx'
            source.write_bytes(b'fake house FBX')
            store = RealEstateStore(root)
            with patch('real_estate.store.inspect', return_value=source_report()):
                row = store.register({'sourcePath': str(source), 'houseType':'house', 'level':1,
                    'variant':'01', 'textures':{}, 'textureReferences':{}})
            slug = row['slug']
            self.assertEqual(row['skeleton']['carrierBones'], BONES)
            revision = root/'house.fbx'
            revision.write_bytes(b'fake revision FBX')
            with patch('real_estate.mesh_revisions.inspect_selected', return_value={'meshes':[static_mesh()]}):
                row = store.replace_mesh(slug, 'house', str(revision), expected_revision=row['revision'])
            self.assertEqual(row['skeleton']['carrierBones'], BONES)
            exported = json.loads((root/'assets/manifests/real-estate.json').read_text(encoding='utf-8'))
            self.assertEqual(exported['items'][0]['skeleton']['carrierBones'], BONES)
            self.assertEqual(row['meshParts'], ['house'])
            # Studio consumer uses the same canonical manifest, not visual bone ownership.
            row['status']='PUBLISHED'
            row['rigAssets']={p:{'assetId':str(i+1),'publishedSha256':row['rigPublicationHashes'][p]}
                              for i,p in enumerate(('rig_carrier','house'))}
            captured = {}
            def loader(*a, **kw):
                captured.update(kw['metadata'])
                return {'realEstateStats':{'bonesValidated':True, 'rigsValidated':2,
                                           'texturesApplied':0,'placedSyncVersion':3}}
            with patch.object(store,'get', return_value=row):
                RealEstateStudioSync(store, loader).sync(slug)
            self.assertEqual(captured['expectedCarrierBones'], NAMES)
            self.assertEqual(captured['expectedMeshes'], {'house':[]})

    @unittest.skipUnless(shutil.which('node'), 'Node unavailable')
    def test_ui_separates_carrier_from_visual_mesh(self):
        code = r'''
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const elements={}, $=id=>elements[id]??(elements[id]={innerHTML:'',hidden:true,textContent:'',value:'',addEventListener(){}});
const ctx=vm.createContext({$,esc:s=>String(s??''),window:{},localStorage:{getItem(){return null},setItem(){}},request(){},toast(){}});
vm.runInContext(fs.readFileSync(process.argv[2],'utf8'),ctx);
vm.runInContext(fs.readFileSync(process.argv[1],'utf8'),ctx);
vm.runInContext('realEstateRenderRigs',ctx)(JSON.parse(process.argv[3]),[]);
assert.match($('real-estate-rig').textContent,/rig_carrier: 4 костей при публикации/);
assert.match($('real-estate-rig').textContent,/house: 0 костей при публикации/);
for (const name of ['chest_01_socket','house_floor_01_spawn_socket','house_seat_01_socket','land_spawn_01_socket']) assert.ok($('real-estate-bone-list').innerHTML.includes(name));
'''
        result = subprocess.run([shutil.which('node'),'-e',code,
            str(ROOT/'system/control-center/static/real-estate.js'),
            str(ROOT/'system/control-center/static/mesh-authoring.js'),
            json.dumps(publication_analysis(source_report()))],capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)


if __name__ == '__main__':
    unittest.main()
