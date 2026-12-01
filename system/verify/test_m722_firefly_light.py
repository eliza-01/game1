"""M722: opt-in Firefly lighting, authoring/preview and runtime transport."""
import base64
import struct
import unittest
from pathlib import Path
from xml.etree import ElementTree as ET
import test_m390_location_composite_runtime as fixtures

ROOT = Path(__file__).resolve().parents[2]
def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class FireflyLightM722(unittest.TestCase):
    def test_opt_in_and_preview_contract(self):
        ui = read('system/studio-plugin/fire-tuner/fire_bone.lua')
        runtime = read('src/client/world/BoneOrbController.luau')
        create = ui.split('local function createFirefly()', 1)[1].split('local previewEnabled', 1)[0]
        preview_part = ui.split('local function getPreviewPart()', 1)[1].split('local function updatePreview', 1)[0]
        preview = ui.split('local function updatePreview', 1)[1].split('local previewAccumulator', 1)[0]
        self.assertIn('effect:SetAttribute("LightEnabled", false)', create)
        self.assertIn('addToggle("Firefly casts light"', ui)
        self.assertIn('currentOrb:SetAttribute("LightEnabled", value)', ui)
        self.assertIn('lightEnabled = currentOrb:GetAttribute("LightEnabled") == true', ui)
        self.assertIn('currentOrb:SetAttribute("LightEnabled", o.lightEnabled == true)', ui)
        self.assertNotIn('Instance.new("PointLight")', preview_part)
        self.assertLess(preview.index('orb:GetAttribute("LightEnabled") == true'), preview.index('Instance.new("PointLight")'))
        self.assertIn('elseif light then\n        light:Destroy()', preview)
        self.assertIn('light.Archivable = false', preview)
        part = runtime.split('local function orbPart()', 1)[1].split('local function remove', 1)[0]
        configure = runtime.split('local function configure(', 1)[1].split('local function add(', 1)[0]
        self.assertNotIn('Instance.new("PointLight")', part)
        self.assertLess(configure.index('attachment:GetAttribute("LightEnabled") ~= true'), configure.index('Instance.new("PointLight")'))
        self.assertIn('light:Destroy(); state.light = nil', configure)
        self.assertIn('part.Material = Enum.Material.Neon', part)
        self.assertEqual(runtime.count('RunService.Heartbeat:Connect'), 1)
        self.assertNotIn('LightEnabled', runtime.split('local function animate()', 1)[1])

    def test_runtime_keeps_authored_opt_in_and_legacy_absence(self):
        fixture = fixtures.CompositeRuntime('test_effects_carrier_and_joints_survive_and_mesh_content_does_not')
        fixture.setUp()
        try:
            tree = ET.parse(fixture.source)
            model = next(n for n in tree.iter('Item') if n.get('referent') == 'MODEL')
            bone = next(n for n in model.iter('Item') if n.get('referent') == 'BONE')
            def packed_string(value):
                b = value.encode('utf-8')
                return struct.pack('<I', len(b)) + b
            def attribute_blob(attributes):
                return base64.b64encode(struct.pack('<I', len(attributes)) + b''.join(
                    packed_string(k) + b'\x03' + bytes([v]) for k, v in attributes.items())).decode('ascii')
            tags = base64.b64encode(b'Game1LightOrb').decode('ascii')
            expected = {}
            for i, flag in enumerate((None, False, True)):
                ref = f'ORB{i}'
                orb = fixtures.item(bone, 'Attachment', f'Game1OrbEffect{i}', ref)
                attrs = {'Enabled': True}
                if flag is not None:
                    attrs['LightEnabled'] = flag
                expected[ref] = attribute_blob(attrs)
                props = orb.find('Properties')
                ET.SubElement(props, 'BinaryString', name='AttributesSerialize').text = expected[ref]
                ET.SubElement(props, 'BinaryString', name='Tags').text = tags
            fixture.rows[0]['hierarchy'] = fixtures.snapshot(model)
            tree.write(fixture.source, encoding='utf-8', xml_declaration=True)
            result, _ = fixture.compile()
            bone = next(n for n in result.iter('Item') if n.get('referent') == 'BONE')
            for ref, attrs in expected.items():
                orb = next(n for n in bone.findall('Item') if n.get('referent') == ref)
                self.assertEqual(orb.get('class'), 'Attachment')
                self.assertEqual(orb.findtext('./Properties/BinaryString[@name="AttributesSerialize"]'), attrs)
                self.assertEqual(orb.findtext('./Properties/BinaryString[@name="Tags"]'), tags)
                self.assertEqual(orb.findall('Item'), [])
        finally:
            fixture.doCleanups()

if __name__ == '__main__':
    unittest.main()
