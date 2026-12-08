"""M787 settings, runtime admission and deterministic client engine doubles."""
from pathlib import Path
import copy
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from options_store import OptionsStore, GRASS_DEFAULTS, normalize_asset_mechanics
from mechanics.catalog import snapshot, permitted_source
from services.location_streaming_config import DEFAULT_SETTINGS, runtime_mode, catalog_mode, resolve_catalog_modes

class GrassM787(unittest.TestCase):
    def test_existing_settings_migration(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = OptionsStore(Path(tmp))
            previous = store.update({'assetMechanics': {'gates_01': {'openSeconds': 3, 'reverse': True}},
                                     'rotations': {'windmill_02': {'secondsPerRevolution': 6}},
                                     'playerSwimming': {'idleImmersionStuds': 4.7}})
            previous['assetMechanics'].pop('grass_02')
            store.manifest_path.write_text(json.dumps(previous), encoding='utf-8')
            store = OptionsStore(Path(tmp)); result = store.snapshot()
            self.assertEqual(result['assetMechanics'].pop('grass_02'), GRASS_DEFAULTS)
            self.assertEqual(result, previous)
            saved = store.update({'assetMechanics': {'grass_02': {'windDegrees': 12, 'maxBones': 120}}})
            self.assertEqual(saved['assetMechanics']['gates_01'], previous['assetMechanics']['gates_01'])
            self.assertEqual(saved['rotations'], previous['rotations'])
            self.assertEqual(saved['playerSwimming'], previous['playerSwimming'])
            self.assertEqual(OptionsStore(Path(tmp)).snapshot(), saved)
            self.assertIn('maxBones = 120', store.registry_path.read_text(encoding='utf-8'))

    def test_validation(self):
        for bad in ({'windDegrees': -1}, {'windPeriod': 0}, {'contactEnabled': 1},
                    {'farDistance': 10}, {'maxBones': 12.5}, {'maxBones': 601},
                    {'contactRadius': float('nan')}, {'unknown': 1}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                normalize_asset_mechanics({'grass_02': bad})
        self.assertEqual(normalize_asset_mechanics({'grass_02': {'windDegrees': 0}})['grass_02']['windDegrees'], 0)

    def test_catalog_fields_and_runtime_policy(self):
        domains = {d['id']:d for d in snapshot()['domains']}
        grass = next(i for i in domains['assets']['items'] if i['id']=='grass-02')
        for source in grass['sources']:
            self.assertEqual(permitted_source(grass['id'],source['id']), (source['path'], source['title']))
            self.assertTrue((ROOT/source['path']).is_file())
        js = (ROOT/'system/control-center/static/mechanics.js').read_text(encoding='utf-8')
        for field in GRASS_DEFAULTS:
            self.assertIn("['"+field+"',",js)
        settings = copy.deepcopy(DEFAULT_SETTINGS)
        for mode in ('auto','full','lod1','lod2','off'):
            settings['modes']['grass_02'] = mode
            self.assertEqual(runtime_mode(settings,'grass_02'),'off')
        self.assertEqual(runtime_mode(settings,'windmill_02'),'full')
        self.assertEqual(catalog_mode({'slug':'grass_02','lod1':{'status':'PUBLISHED','modelAssetId':'123'}}),'off')
        self.assertEqual(resolve_catalog_modes(settings,{'grass_02':'lod1'})['modes']['grass_02'],'off')

    def test_compiler_preserves_grass_rig(self):
        from types import SimpleNamespace
        from xml.etree import ElementTree as ET
        from test_location_runtime_build import fixture, part, sample_cframe
        from services.location_runtime_build import RuntimePlaceBuilder, build_rows
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); source, rows = fixture(root)
            tree = ET.parse(source)
            folder = next(n for n in tree.iter('Item') if n.get('class') == 'Folder')
            model = ET.SubElement(folder, 'Item', {'class':'Model','referent':'RBX_GRASS'})
            ET.SubElement(ET.SubElement(model,'Properties'),'string',name='Name').text='grass_02__pilot'
            part(model,'grass_02','MeshPart',sample_cframe(3),[12,1,10],'900','RBX_GRASS_VIS')
            carrier = part(model,'rig_carrier','MeshPart',sample_cframe(3),[.001,.001,.001],'901','RBX_GRASS_CARRIER')
            def bone(parent,name):
                b = ET.SubElement(parent,'Item',{'class':'Bone','referent':'RBX_BONE_'+name})
                ET.SubElement(ET.SubElement(b,'Properties'),'string',name='Name').text=name
                return b
            pivot = bone(carrier,'root')
            for i in range(1,13): bone(pivot,f'grass_bend_{i:02d}')
            tree.write(source,encoding='utf-8',xml_declaration=True)
            for row in rows:
                row['hierarchy'][1].update(canCollide=False,canQuery=False)
            report = {'placements':rows+[{'slug':'grass_02','path':'Workspace.Fences.grass_02__pilot'}]}
            registry = SimpleNamespace(revisions=SimpleNamespace(get=lambda _:report))
            overview = {'snapshot':{'freshness':'SCANNED_THIS_SESSION','catalogMatches':True,'revisionId':1},
                        'items':[{'slug':row['slug'],'count':1,'fullStatus':'PUBLISHED','fullModelId':'123',
                                  'lod1Status':'PUBLISHED','lod1ModelId':'124'} for row in report['placements']]}
            settings = copy.deepcopy(DEFAULT_SETTINGS); settings['modes']['grass_02']='lod1'
            selected = build_rows(overview,registry,settings)
            self.assertEqual(selected,rows)
            builder = RuntimePlaceBuilder(root); plan = builder.inspect(selected,settings)
            result = builder.prepare(selected,settings=settings,expected_sha=plan['sourceSha256'],snapshot_id=1,catalog_digest='fixture')
            compiled = ET.parse(result['runtimePath'])
            saved = next(n for n in compiled.iter('Item') if n.get('referent')=='RBX_GRASS')
            self.assertEqual(ET.tostring(saved),ET.tostring(model))
            self.assertEqual(sum(n.get('class')=='Bone' for n in saved.iter('Item')),13)

    def test_actual_pose_and_controller(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('standalone Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/grass_m787.lua')], cwd=ROOT, check=True, timeout=15)

if __name__ == '__main__': unittest.main()
