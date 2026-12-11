"""M754: immutable Extra evidence, actual Lua copy policy, fail-closed Scan/XML mode consistency."""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree as ET
from test_location_place_registry_m240 import FakeAssets, row
from test_location_runtime_build import fixture
from services.place_registry.catalog import build_catalog, validate_report
from services.place_registry.coordinator import LocationPlaceRegistry
from services.location_runtime_build import RuntimePlaceBuilder

ROOT = Path(__file__).resolve().parents[2]

def src(name):
    return (ROOT / name).read_text(encoding='utf-8')

class PlacementAppearanceM754(unittest.TestCase):
    def test_scan_evidence_and_summary(self):
        catalog = build_catalog(FakeAssets())
        item = row()
        item.update(appearanceOverride=True, extraAppearance=[{
            'name':'fence', 'material':'Ice', 'color':'#AABBCC', 'texture':'',
            'materialVariant':'', 'surfaceAppearance':False}])
        report = {'schemaVersion':1, 'placements':[item]}
        self.assertEqual(validate_report(report, catalog)[0]['extraAppearance'][0]['material'], 'Ice')
        self.assertEqual(LocationPlaceRegistry._summary([item])['extraPlacements'], 1)
        item['extraAppearance'][0]['color'] = 'bad'
        with self.assertRaisesRegex(ValueError, 'Extra appearance evidence'):
            validate_report(report, catalog)
        item.pop('extraAppearance')
        item.pop('appearanceOverride')
        self.assertEqual(LocationPlaceRegistry._summary(validate_report(report, catalog))['extraPlacements'], 0)

    def test_extra_flag_change_is_blocked_even_if_saved_after_scan(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            path, rows = fixture(root)
            builder = RuntimePlaceBuilder(root)
            rows[0]['appearanceOverride'] = True
            with self.assertRaisesRegex(ValueError, 'Extra flag differs from Scan'):
                builder.inspect(rows)
            rows[0].pop('appearanceOverride')
            tree = ET.parse(path)
            model = next(n for n in tree.iter('Item') if n.get('referent') == 'RBX_MODEL_0')
            ET.SubElement(model.find('Properties'), 'BinaryString', name='AttributesSerialize').text = base64.b64encode(b'\x01\x00\x00\x00\x17\x00\x00\x00Game1AppearanceOverride\x03\x01').decode()
            tree.write(path, encoding='utf-8', xml_declaration=True)
            with self.assertRaisesRegex(ValueError, 'Extra flag differs from Scan'):
                builder.inspect(rows)
            meta = builder.inspect(rows[1:])
            result = builder.prepare(rows[1:], expected_sha=meta['sourceSha256'], snapshot_id=1, catalog_digest='test')
            runtime = ET.parse(result['runtimePath'])
            remaining = next(n for n in runtime.iter('Item') if n.get('referent') == 'RBX_MODEL_0')
            self.assertEqual(ET.tostring(remaining), ET.tostring(model))

    def test_actual_lua_override_mapping(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable; Studio test still required')
        module = src('system/studio-plugin/modules/StudioPlacementAppearanceOverride.luau')
        # Folder lookup belongs to Install; the mapping fixture does not install UI.
        module = module.replace('local SystemFolders = require(script.Parent.WorkspaceSystemFolders)', '')
        module = module.replace('local Physics = require(script.Parent.StudioMeshPhysicsCore)', '')
        module = module.replace('local Carrier = require(script.Parent.StudioLocationRigCarrier)', '')
        module = module.replace('return table.freeze(Extra)', 'return Extra')
        code = src('system/verify/placement_appearance_m754.lua').replace('-- MODULE', module)
        with tempfile.TemporaryDirectory() as td:
            file = Path(td)/'test.lua'
            file.write_text(code, encoding='utf-8')
            result = subprocess.run([lua,str(file)], capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)

    def test_all_authoring_and_runtime_entrypoints_guard_extra(self):
        base='system/studio-plugin/modules/'
        for name, call in (('StudioPlaceRegistrySync','Extra.CopyToIncoming(root,stage)'),
                           ('DecoPlacedAssetSync','Extra.CopyToIncoming(model,stage)')):
            text = src(base+name+'.luau')
            self.assertLess(text.index(call), text.index('RigSwap.Prepare('))
        self.assertIn('or Extra.Enabled(mesh)', src(base+'StudioLocationVisualAppearance.luau'))
        self.assertIn('chosenParts[part] and not Extra.Enabled(model)', src(base+'DecoPlacedAssetSync.luau'))
        self.assertIn('or Extra.Enabled(part)', src(base+'StudioPublishedMeshHistory.luau'))
        self.assertIn('Extra.Enabled(ref.root)~=(ref.row.appearanceOverride==true)',src(base+'StudioPlaceRegistryInventory.luau'))
        self.assertIn('Game1AppearanceOverride',src('src/server/world/EnvironmentAssetVisuals.luau'))
        self.assertIn('Game1AppearanceOverride',src('src/client/world/StudioLodPreviewAdapter.luau'))
        self.assertIn('Restore Standard before replacing',src(base+'StudioLocationInstanceReplace.luau'))
        modules=json.loads(src('system/studio-plugin/plugin.project.json'))['tree']['modules']
        self.assertIn('StudioPlacementAppearanceOverride',modules)
