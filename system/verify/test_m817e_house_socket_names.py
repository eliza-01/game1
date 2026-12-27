"""M817e: canonical door action and one-shot plant socket migrations."""
import copy
import json
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
from types import SimpleNamespace as NS
import unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from migrations.m817e_house_socket_names import migrate, migrate_document, OLD_DOOR
from socket_volume_store import SocketVolumeStore, validate, coverage, DOOR_HINGE
from real_estate.rig_features import feature_warnings, legacy_plant_name


def box():return {'frame':[1,2,3,1,0,0,0,1,0,0,0,1],'size':[4,5,6]}
def fixture():
    return {'schemaVersion':1,'revision':18,'records':{'real_estate':{'house_level5_01':{
        'groups':{'room':{'anchor':'houseplant_010','volume':box()}},
        'sockets':{OLD_DOOR:{'anchor':DOOR_HINGE,'group':'room','use':box(),'aim':box()}}}},'location_assets':{}}}

class M817e(unittest.TestCase):
    def test_exact_migration_and_idempotence(self):
        old=fixture();expected=copy.deepcopy(old);expected['revision']=19
        row=expected['records']['real_estate']['house_level5_01'];row['sockets'][DOOR_HINGE]=row['sockets'].pop(OLD_DOOR);row['groups']['room']['anchor']='houseplant_10_socket'
        self.assertEqual(migrate_document(old),expected);self.assertEqual(migrate_document(expected),expected);self.assertEqual(old,fixture())
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);manifest=root/'assets/manifests/socket-volumes.json';registry=root/'src/shared/world/SocketVolumeRegistry.luau'
            for p in (manifest,registry):p.parent.mkdir(parents=True,exist_ok=True)
            manifest.write_text(json.dumps(old));registry.write_text('old registry');before=manifest.read_bytes()
            self.assertTrue(migrate(root)['changed']);self.assertEqual(json.loads(manifest.read_text()),expected)
            self.assertEqual(registry.read_text(),SocketVolumeStore._compiled(expected));self.assertFalse(migrate(root)['changed'])
            self.assertEqual((root/'.control-center/backups/m817e-house-sockets/socket-volumes.json').read_bytes(),before)
    def test_reject_conflicts_and_unproven_anchor(self):
        for conflict in (True,False):
            data=fixture();sockets=data['records']['real_estate']['house_level5_01']['sockets']
            if conflict:sockets[DOOR_HINGE]=copy.deepcopy(sockets[OLD_DOOR])
            else:sockets[OLD_DOOR]['anchor']=OLD_DOOR
            before=copy.deepcopy(data)
            with self.assertRaises(ValueError):migrate_document(data)
            self.assertEqual(data,before)
        with self.assertRaises(ValueError):validate('real_estate',fixture()['records']['real_estate']['house_level5_01'])
    def test_source_names_and_contract(self):
        for i in range(1,16):self.assertEqual(legacy_plant_name(f'houseplant_0{i}'),f'houseplant_{i:02d}_socket')
        raw={'houseArmatureBones':[{'name':DOOR_HINGE},{'name':OLD_DOOR},{'name':'houseplant_010'}],'meshes':[{'name':'door','bones':[{'name':DOOR_HINGE}],'influencedBones':[DOOR_HINGE]}]}
        before=copy.deepcopy(raw)
        self.assertEqual({x['code'] for x in feature_warnings(raw)},{'retired_handle_socket','legacy_plant_socket'})
        self.assertEqual(coverage('real_estate',{'slug':'house_level5_01','skeleton':raw}, {'groups':{},'sockets':{}})['expected'],[DOOR_HINGE]);self.assertEqual(raw,before)
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua unavailable')
        for script in ('houseplant_m817e.lua','socket_authoring_m664.lua'):
            subprocess.run([lua,str(ROOT/'system/verify'/script),str(ROOT)],check=True,timeout=15)
    def test_blender_source_migration(self):
        migrate_rig=runpy.run_path(str(ROOT/'system/asset-manager/migrate_houseplant_source.py'))['migrate_rig']
        bones=[NS(name='houseplant_010'),NS(name='houseplant_01')];rig=NS(data=NS(bones=bones))
        self.assertEqual(migrate_rig(rig,[]),2);self.assertEqual([x.name for x in bones],['houseplant_10_socket','houseplant_01_socket']);self.assertEqual(migrate_rig(rig,[]),0)
        bones.append(NS(name='houseplant_010'))
        with self.assertRaises(ValueError):migrate_rig(rig,[])
        self.assertEqual(bones[-1].name,'houseplant_010')
    def test_consumers_use_canonical_identity(self):
        server=(ROOT/'src/server/world/HouseSocketService.luau').read_text();contract=(ROOT/'src/shared/world/HouseSocketContract.luau').read_text()
        self.assertNotIn(OLD_DOOR,server+contract);self.assertIn('houseplant_%02d_socket',contract)
        self.assertIn('local socketByName = Volumes.Anchors(house)',server);self.assertIn('local anchors = Volumes.Anchors(house)',server)
        self.assertNotIn('entry.sockets[descendant.Name] ~= descendant',server)
        self.assertIn('PlantSockets.Normalize', (ROOT/'system/studio-plugin/modules/StudioRealEstateModel.luau').read_text())

    def test_place_and_place_all_canonicalize_template_and_previews(self):
        source=(ROOT/'system/studio-plugin/modules/StudioHousePlacementPreview.luau').read_text()
        self.assertIn('PlantSockets.Normalize(clone)',source)
        self.assertIn('PlantSockets.AssetOwners(plan.slug, ServerStorage)',source)
        self.assertIn('PlantSockets.Plan(owners)',source)
        self.assertIn('PlantSockets.Apply(socketChanges)',source)
        self.assertLess(source.index('PlantSockets.Normalize(clone)'),source.index('clone.Parent = folder'))
        self.assertLess(source.index('verifiedParts = setAndVerifyAnchored(clone, binding.anchored)'),source.index('PlantSockets.Apply(socketChanges)'))
        self.assertLess(source.index('PlantSockets.Apply(socketChanges)'),source.index('for _, previous in ipairs(plan.previous) do'))

    def test_runtime_preflight_plant_names_and_proxy_preservation(self):
        from xml.etree import ElementTree as ET
        from test_m388_house_runtime_integration import build_source, selected, item
        from services.location_runtime_build import RuntimePlaceBuilder
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);source=build_source(root/'place/game1_runtime_source.rbxlx');tree=ET.parse(source)
            carrier=next(n for n in tree.iter('Item') if n.get('referent')=='RBX_CARRIER')
            marker=item(carrier,'houseplant_010','Bone','RBX_PLANT')
            tree.write(source,encoding='utf-8');builder=RuntimePlaceBuilder(root)
            for inputs in ({},selected()):
                with self.assertRaisesRegex(ValueError,'House plant sockets not migrated'):builder.inspect([],house_inputs=inputs)
            marker.find('./Properties/string[@name="Name"]').text='houseplant_10_socket'
            tree.write(source,encoding='utf-8');plan=builder.inspect([],house_inputs=selected())
            result=builder.prepare([],expected_sha=plan['sourceSha256'],snapshot_id=1,catalog_digest='test',house_inputs=selected())
            nodes={n.get('referent'):n for n in ET.parse(result['runtimePath']).iter('Item')}
            self.assertEqual(nodes['RBX_PLANT'].findtext('./Properties/string[@name="Name"]'),'houseplant_10_socket')
            self.assertEqual(nodes['RBX_DOOR_PART'].get('class'),'Part');self.assertEqual(nodes['RBX_HINGE'].get('class'),'Bone')
