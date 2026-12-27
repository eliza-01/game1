"""Procedural settlement must not inherit editor-time house ghosts."""
import base64
import json
from pathlib import Path
import struct
import tempfile
import unittest
from xml.etree import ElementTree as ET
from test_location_runtime_build import fixture, ROOT, RuntimePlaceBuilder
from test_m388_house_runtime_integration import item, selected
from services.runtime_plot_previews import strip


def attrs(node, values):
    def key(data):
        data=data.encode('utf-8');return struct.pack('<I',len(data))+data
    out=[struct.pack('<I',len(values))]
    for k,v in values.items():
        out.append(key(k))
        if type(v) is bool: out.append(b'\x03'+bytes([v]))
        elif type(v) is int: out.append(b'\x06'+struct.pack('<d',v))
        else: out.append(b'\x02'+key(v))
    ET.SubElement(node.find('Properties'),'BinaryString',name='AttributesSerialize').text=base64.b64encode(b''.join(out)).decode()


class PlotPreviewRuntimeTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name);self.source,self.rows=fixture(self.root)
        self.tree=ET.parse(self.source);r=self.tree.getroot();w=r.find('./Item[@class="Workspace"]')
        plots=item(w,'Plots','Folder','PLOTS');plot=item(plots,'01','Folder','PLOT1')
        self.houses=item(plot,'Houses','Folder','HOUSES');self.preview=item(self.houses,'house_level5_01','Model','PREVIEW')
        attrs(self.preview,{'Game1PlotHousePreview':True,'Game1PlotIndex':1,'Game1RealEstateSlug':'house_level5_01'})
        assembly=item(self.preview,'DoorAssembly','Model','DOOR_ASSEMBLY');item(assembly,'door','MeshPart','DOOR')
        item(self.preview,'window','Part','PROXY');item(plot,'Volume','Part','VOLUME')
        p2=item(plots,'02','Folder','PLOT2');h2=item(p2,'Houses','Folder','HOUSES2');item(h2,'house_level4_01','Model','STATIC')
        ss=item(r,'ServerStorage','ServerStorage','SS');estate=item(ss,'real_estate','Folder','ESTATE');folder=item(estate,'house_level5_01','Folder','TYPE');models=item(folder,'model','Folder','MODELS')
        t=item(models,'house_level5_01','Model','TEMPLATE');attrs(t,{'Game1RealEstateTemplate':True,'Game1RealEstateSlug':'house_level5_01'})
        item(t,'door','MeshPart','TEMPLATE_DOOR')
        self.tree.write(self.source,encoding='utf-8',xml_declaration=True)

    def test_build_excludes_preview_and_old_static_lod_records(self):
        original=self.source.read_bytes();builder=RuntimePlaceBuilder(self.root)
        plan=builder.inspect(self.rows,house_inputs=selected())
        self.assertEqual(plan['plotPreviewsToStrip'],{'houses':1,'instances':4,'byType':{'house_level5_01':1}})
        self.assertEqual(plan['houseCount'],0)
        self.assertEqual(plan['untouchedHouseCounts'],{'house_level4_01':1})
        result=builder.prepare(self.rows,expected_sha=plan['sourceSha256'],snapshot_id=1,catalog_digest='test',house_inputs=selected())
        self.assertEqual(result['removedPlotPreviews'],plan['plotPreviewsToStrip'])
        self.assertEqual(result['housePlacements'],0)
        self.assertEqual(result['convertedHouseVisualMeshParts'],0)
        self.assertEqual(original,self.source.read_bytes());self.assertEqual(original,Path(result['backupPath']).read_bytes())
        tree=ET.parse(result['runtimePath']); refs={i.get('referent') for i in tree.iter('Item')}
        self.assertFalse(refs & {'PREVIEW','DOOR_ASSEMBLY','DOOR','PROXY'})
        self.assertTrue({'PLOTS','PLOT1','HOUSES','VOLUME','STATIC','TEMPLATE','TEMPLATE_DOOR'}<=refs)
        self.assertEqual(tree.find('.//Item[@referent="TEMPLATE_DOOR"]').get('class'),'MeshPart')
        marker=next(n for n in tree.iter('Item') if n.findtext('./Properties/string[@name="Name"]')=='Game1LocationRuntimeManifest')
        payload=json.loads(marker.findtext('./Properties/string[@name="Value"]'))
        self.assertNotIn('houses',payload)

    def test_external_reference_blocked_atomically(self):
        other=item(self.tree.getroot(),'Reference','ObjectValue','REF');ET.SubElement(other.find('Properties'),'Ref',name='Value').text='DOOR'
        before=ET.tostring(self.tree.getroot())
        with self.assertRaisesRegex(ValueError,'external reference'):strip(self.tree)
        self.assertEqual(before,ET.tostring(self.tree.getroot()))

    def test_wrong_plot_identity_is_blocked(self):
        self.preview.find('./Properties/BinaryString').clear();self.preview.find('./Properties/BinaryString').set('name','AttributesSerialize')
        # Replace the empty element, not introduce duplicate attribute properties.
        self.preview.find('Properties').remove(self.preview.find('./Properties/BinaryString'))
        attrs(self.preview,{'Game1PlotHousePreview':True,'Game1PlotIndex':2,'Game1RealEstateSlug':'house_level5_01'})
        with self.assertRaisesRegex(ValueError,'managed identity'):strip(self.tree)

    def test_flag_false_is_not_removed(self):
        self.preview.find('Properties').remove(self.preview.find('./Properties/BinaryString'))
        attrs(self.preview,{'Game1PlotHousePreview':False,'Game1PlotIndex':1,'Game1RealEstateSlug':'house_level5_01'})
        self.assertEqual(strip(self.tree)[1]['houses'],0)

    def test_legacy_socket_is_still_checked_before_removing_preview(self):
        item(self.preview,'houseplant_01','Bone','LEGACY');self.tree.write(self.source,encoding='utf-8',xml_declaration=True)
        with self.assertRaisesRegex(ValueError,'House plant sockets not migrated'):
            RuntimePlaceBuilder(self.root).inspect(self.rows)
