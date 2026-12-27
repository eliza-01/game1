"""Procedural house LOD compiles one template per type, not editor previews."""
import copy,json,tempfile,unittest
from pathlib import Path
from xml.etree import ElementTree as ET
from test_m388_house_runtime_integration import build_source,selected,item,basepart,FRAME
from test_runtime_plot_previews import attrs
from services.location_runtime_build import RuntimePlaceBuilder

class ProceduralHouseLod(unittest.TestCase):
    def test_stripped_previews_runtime_template_and_two_bound_plots(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);source=build_source(root/'place/game1_runtime_source.rbxlx')
            tree=ET.parse(source); ws=tree.find('./Item[@class="Workspace"]');plots=ws.find('./Item');plot=plots.find('./Item');houses=plot.find('./Item')
            full=houses.find('./Item'); houses.remove(full)
            door = full.find('.//Item[@referent="RBX_DOOR_PART"]')
            door_properties = door.find('Properties')
            door_properties.find('bool[@name="CanCollide"]').text = 'false'
            for flag in ('CanTouch', 'CanQuery'):
                ET.SubElement(door_properties, 'bool', name=flag).text = 'false'
            attrs(door, {'Game1HouseHingeVisual': True})
            authored_box = basepart(full, '__Game1HingeCollider_door', 'Part', 'RBX_DOOR_BOX')
            attrs(authored_box, {'Game1HouseHingeCollider': 'door_01_hinge_socket'})
            storage=item(tree.getroot(),'ServerStorage','ServerStorage','SS');estate=item(storage,'real_estate','Folder','ESTATE');folder=item(estate,'house_level5_01','Folder','TYPE');models=item(folder,'model','Folder','MODELS')
            models.append(full); attrs(full,{'Game1RealEstateTemplate':True,'Game1RealEstateSlug':'house_level5_01'})
            preview=copy.deepcopy(full); oldrefs={n.get('referent'):'P_'+n.get('referent') for n in preview.iter('Item')}
            for n in preview.iter('Item'):
                n.set('referent',oldrefs[n.get('referent')]);
                for r in n.findall('./Properties/Ref'):
                    if r.text in oldrefs:r.text=oldrefs[r.text]
            preview.find('Properties').remove(preview.find('./Properties/BinaryString'));attrs(preview,{'Game1PlotHousePreview':True,'Game1PlotIndex':1,'Game1RealEstateSlug':'house_level5_01'});houses.append(preview)
            basepart(plot,'plot_01_volume','Part','VOL1',cf=FRAME)
            p2=item(plots,'02','Folder','PLOT2');item(p2,'Houses','Folder','HOUSES2');basepart(p2,'plot_02_volume','Part','VOL2',cf=[110,*FRAME[1:]])
            tree.write(source,encoding='utf-8');original=source.read_bytes();inputs=selected();cfg=inputs['house_level5_01'];cfg['procedural']=True
            cfg['house']['skeleton'] = {'meshes': [{'name': 'door', 'influencedBones': ['door_01_hinge_socket']}]}
            cfg['placements']=[{'plotIndex':i,'scale':1,'localCFrame':[0,0,0,1,0,0,0,1,0,0,0,1]} for i in (1,2)]
            b=RuntimePlaceBuilder(root);plan=b.inspect([],house_inputs=inputs);self.assertEqual(plan['houseCount'],2);self.assertEqual(plan['plotPreviewsToStrip']['houses'],1)
            result=b.prepare([],expected_sha=plan['sourceSha256'],snapshot_id=1,catalog_digest='test',house_inputs=inputs)
            self.assertEqual(source.read_bytes(),original);self.assertEqual(result['convertedHouseVisualMeshParts'],2)
            out=ET.parse(result['runtimePath']);nodes=list(out.iter('Item'));names=lambda n:n.findtext('./Properties/string[@name="Name"]')
            full_out=next(n for n in nodes if n.get('referent')=='RBX_HOUSE')
            proxy=next(n for n in nodes if names(n)=='house_level5_01__runtime_lod')
            self.assertEqual(ET.tostring(full_out),ET.tostring(full));self.assertEqual({names(n):n.get('class') for n in proxy.iter('Item')}['window_frames_glass'],'Part')
            carrier = next(n for n in proxy.iter('Item') if names(n) == 'door')
            self.assertEqual(carrier.get('class'), 'Part')
            self.assertEqual(carrier.findtext('./Properties/float[@name="Transparency"]'), '1')
            self.assertEqual(names(carrier.find('./Item[@class="Bone"]')), 'door_01_hinge_socket')
            self.assertEqual(sum(names(n) == '__Game1HingeCollider_door' for n in proxy.iter('Item')), 1)
            skins = next(n for n in nodes if names(n) == 'Game1HouseSkinTemplates')
            native = skins.find('./Item/Item')
            self.assertEqual(native.get('class'), 'MeshPart')
            self.assertEqual(names(native.find('./Item[@class="Bone"]')), 'door_01_hinge_socket')
            self.assertEqual(len(list(skins.iter('Item'))), 4)
            self.assertFalse(any(n.get('referent','').startswith('P_RBX') for n in nodes))
            refs={n.get('referent') for n in proxy.iter('Item')};self.assertTrue(all(r.text in refs or r.text=='null' for r in proxy.iter('Ref')))
            marker=next(n for n in nodes if names(n)=='Game1LocationRuntimeManifest');data=json.loads(marker.findtext('./Properties/string[@name="Value"]'))['houses'];self.assertEqual(len(data['types']),1);self.assertEqual([r['pivot'][0] for r in data['placements']],[10,110]);self.assertTrue(all(r['procedural'] for r in data['placements']))
            descriptor = next(p for p in data['types']['house_level5_01']['parts'] if p['name'] == 'door')
            self.assertTrue(descriptor['skinned'])
            self.assertEqual(descriptor['hideFrom'], 400)
            self.assertEqual(descriptor['lod1ModelAssetId'], '')
