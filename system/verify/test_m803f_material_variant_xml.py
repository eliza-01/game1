"""M803f: native BasePart.MaterialVariant serialization and safe fallback."""
import unittest
from xml.etree import ElementTree as ET

import test_m803e_extra_runtime as m803e
from services.location_extra_runtime import compile_appearance


class MaterialVariantXml(unittest.TestCase):
    # Reuse the actual Runtime Builder integration fixture without inheriting tests.
    setUp = m803e.ExtraRuntime.setUp
    node = m803e.ExtraRuntime.node
    save = m803e.ExtraRuntime.save
    build = m803e.ExtraRuntime.build

    def profile(self):
        return compile_appearance(self.rows[0], [self.mesh],
            lambda n: n.findtext('./Properties/string[@name="Name"]'))

    def test_native_xml_compiles_named_variant_and_preserves_manifest(self):
        m803e.set_extra(self.model, self.mesh, self.rows[0])
        self.mesh.find('./Properties/string[@name="MaterialVariantSerialized"]').text = 'FrozenStone'
        self.rows[0]['extraAppearance'][0]['materialVariant'] = 'FrozenStone'
        meta, result, tree = self.build()
        self.assertEqual(meta['streamedExtra'], 1)
        self.assertEqual(meta['residentExtra'], [])
        self.assertEqual(m803e.read_manifest(tree)['placements'][0]['extraSolid']['uniform']['materialVariant'], 'FrozenStone')

    def test_api_spelling_accepted_for_old_xml(self):
        m803e.set_extra(self.model, self.mesh, self.rows[0])
        self.mesh.find('./Properties/string[@name="MaterialVariantSerialized"]').set('name', 'MaterialVariant')
        profile, reason = self.profile()
        self.assertIsNone(reason)
        self.assertEqual(profile['uniform']['materialVariant'], '')

    def test_scan_mismatch_preserves_original_model(self):
        m803e.set_extra(self.model, self.mesh, self.rows[0])
        self.mesh.find('./Properties/string[@name="MaterialVariantSerialized"]').text = 'DifferentVariant'
        before = ET.tostring(self.model)
        meta, _, tree = self.build()
        self.assertEqual(meta['streamedExtra'], 0)
        self.assertIn('MaterialVariant differs from Scan', meta['residentExtra'][0]['reason'])
        self.assertEqual(ET.tostring(next(n for n in tree.iter('Item') if n.get('referent') == 'RBX_MODEL_0')), before)

    def test_missing_duplicate_and_wrong_type_do_not_compile(self):
        m803e.set_extra(self.model, self.mesh, self.rows[0])
        props = self.mesh.find('Properties')
        native = props.find('string[@name="MaterialVariantSerialized"]')
        props.remove(native)
        profile, reason = self.profile()
        self.assertIsNone(profile)
        self.assertIn('missing or duplicate', reason)
        props.append(native)
        duplicate = ET.SubElement(props, 'string', name='MaterialVariant')
        profile, reason = self.profile()
        self.assertIsNone(profile)
        self.assertIn('missing or duplicate', reason)
        props.remove(duplicate)
        native.tag = 'Ref'
        profile, reason = self.profile()
        self.assertIsNone(profile)
        self.assertIn('MaterialVariant differs', reason)


if __name__ == '__main__':
    unittest.main()
