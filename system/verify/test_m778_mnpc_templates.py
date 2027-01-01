"""M778 hierarchy, Runtime gate, stable layer identity, actual migration module."""
from pathlib import Path
import copy
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from mnpc_asset_naming import studio_template_parts
from services.mnpc_template_runtime_validation import validate
from services.native_layer_catalog import _visual_provenance, _job_digest, digest


def item(parent, name, cls):
    node = ET.SubElement(parent, 'Item', {'class': cls})
    ET.SubElement(ET.SubElement(node, 'Properties'), 'string', {'name': 'Name'}).text = name
    return node


class Templates(unittest.TestCase):
    def test_paths(self):
        self.assertEqual(studio_template_parts('monster','mandragora'), ('monsters','mandragora','model','mandragora_01'))
        self.assertEqual(studio_template_parts('monster','mandragora_02'), ('monsters','mandragora','model','mandragora_02'))
        self.assertEqual(studio_template_parts('npc','guard_01'), ('npcs','guard','model','guard_01'))
        self.assertEqual(studio_template_parts('npc','guard_02'), ('npcs','guard','model','guard_02'))
        self.assertEqual(studio_template_parts('npc','warsmith'), ('npcs','warsmith','model','warsmith_01'))

    def test_runtime_gate(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            manifest = root/'assets/manifests/npcs.json'
            manifest.parent.mkdir(parents=True)
            rows = [{'slug': f'guard_0{i}', 'server_storage_path': f'ServerStorage.npcs.guard.model.guard_0{i}', 'status': 'PUBLISHED'} for i in (1,2)]
            manifest.write_text(json.dumps({'items':rows}), encoding='utf-8')
            tree = ET.ElementTree(ET.Element('roblox'))
            ss = item(tree.getroot(),'ServerStorage','ServerStorage'); repo = item(ss,'npcs','Folder')
            old = item(repo,'guard_01','Folder'); container = item(old,'model','Folder'); item(container,'guard_01','Model')
            with self.assertRaisesRegex(ValueError,'old template'):
                validate(root,tree)
            repo.remove(old)
            group = item(repo,'guard','Folder'); container = item(group,'model','Folder'); item(container,'guard_01','Model')
            with self.assertRaisesRegex(ValueError,'missing published'):
                validate(root,tree)
            item(container,'guard_02','Model'); validate(root,tree)
            item(container,'guard_02','Model')
            with self.assertRaisesRegex(ValueError,'duplicate'):
                validate(root,tree)

    def test_rarity_alpha_requires_synced_native_donor(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            manifest=root/'assets/manifests/monsters.json'
            manifest.parent.mkdir(parents=True)
            manifest.write_text(json.dumps({'items':[{'slug':'mandragora','status':'PUBLISHED',
                'server_storage_path':'ServerStorage.monsters.mandragora.model.mandragora_01'}]}))
            registry=root/'src/server/monster/MonsterTintRegistry.luau';registry.parent.mkdir(parents=True)
            registry.write_text('JSONDecode([==['+json.dumps({'meshProfiles':{'mandragora':{'rare':{
                'meshes':{'leaves':{'alphaEnabled':True,'assetId':'765'}}}}}})+']==])')
            tree=ET.ElementTree(ET.Element('roblox'))
            ss=item(tree.getroot(),'ServerStorage','ServerStorage')
            repo=item(ss,'monsters','Folder');group=item(repo,'mandragora','Folder')
            container=item(group,'model','Folder');model=item(container,'mandragora_01','Model')
            with self.assertRaisesRegex(ValueError,'Monster rarity alpha surface missing'):
                validate(root,tree)
            donors=item(model,'Game1RaritySurfaces','Folder');item(donors,'Image765','SurfaceAppearance')
            validate(root,tree)

    def test_migration_real_module(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/mnpc_template_migration_m778.lua'),str(ROOT/'src/server/dev/MnpcTemplateMigration.luau')], check=True, timeout=15)

    def test_layer_proof_key_unchanged_only_for_path_move(self):
        visual = {'serverStoragePath':'ServerStorage.npcs.guard_02.model.guard_02','modelAssetId':'123','modelSha256':'abc','loadout':{}}
        old = {'kind':'npc','identity':'guard_02','profiles':[{'kind':'npc','identity':'guard_02','visual':visual,'visualFingerprint':digest(visual)}]}
        new = copy.deepcopy(old)
        profile = new['profiles'][0]
        profile['visual']['serverStoragePath'] = 'ServerStorage.npcs.guard.model.guard_02'
        profile['visualFingerprint'] = digest(_visual_provenance('npc','guard_02',profile['visual']))
        self.assertEqual(_job_digest(new),digest(old))
        profile['visual']['modelAssetId']='456'
        self.assertNotEqual(_job_digest(new),digest(old))

    def test_bridge_and_runtime_consumers(self):
        read = lambda p: (ROOT/p).read_text(encoding='utf-8')
        self.assertIn('2 if placement_mode == "monster-rig" else 1',read('system/control-center/studio_bridge.py'))
        sync=read('system/studio-plugin/modules/StudioModelLoadCommands.luau')
        self.assertIn('validateActorDestination(data)',sync)
        self.assertIn('M778 old template exists',sync)
        self.assertIn('row.serverStoragePath',read('system/studio-plugin/modules/NpcSpawnPreview.luau'))
        for path in ('src/server/monster/MonsterVisualResolver.luau','src/server/npc/NpcSpawnerService.luau','system/studio-plugin/modules/StudioMnpcAssemblyCapture.luau','system/studio-plugin/modules/StudioHitboxAssetCapture.luau'):
            self.assertIn('definition.serverStoragePath',read(path))
        self.assertIn('validate_mnpc_templates(self.root, tree)',read('system/control-center/services/location_runtime_build.py'))
