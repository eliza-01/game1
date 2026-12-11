"""Extra appearance integration: saved XML, manifest, renderer and safe fallback."""
import base64
import copy
import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree as ET

from test_location_runtime_build import fixture
from services.location_runtime_build import RuntimePlaceBuilder, _read_embedded_manifest, RUNTIME_MANIFEST_NAME
from services.location_extra_runtime import compile_appearance
from services.location_streaming_config import DEFAULT_SETTINGS

ROOT = Path(__file__).resolve().parents[2]


def set_extra(model, mesh, row, material='Ice', token=1536, color='AABBCC', texture=''):
    attr = b'Game1AppearanceOverride'
    ET.SubElement(model.find('Properties'), 'BinaryString', name='AttributesSerialize').text = base64.b64encode(
        struct.pack('<II', 1, len(attr)) + attr + b'\x03\x01').decode()
    props = mesh.find('Properties')
    for tag, name, value in [('token','Material',str(token)), ('Color3uint8','Color3uint8',str(int('FF'+color,16))),
                             ('string','MaterialVariantSerialized',''), ('float','Transparency','0.2'), ('float','Reflectance','0.1'),
                             ('bool','DoubleSided','true'), ('bool','CastShadow','false')]:
        ET.SubElement(props, tag, name=name).text = value
    content = ET.SubElement(props,'Content',name='TextureContent')
    ET.SubElement(content,'uri' if texture else 'null').text = texture or None
    row.update(appearanceOverride=True, extraAppearance=[{'name': mesh.findtext('./Properties/string[@name="Name"]'),
        'material':material, 'color':'#'+color, 'texture':texture, 'materialVariant':'', 'surfaceAppearance':False}])


def read_manifest(tree):
    return _read_embedded_manifest(next(n for n in tree.iter('Item') if n.findtext('./Properties/string[@name="Name"]') == RUNTIME_MANIFEST_NAME))


class ExtraRuntime(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.path,self.rows = fixture(self.root)
        self.tree=ET.parse(self.path)
        self.model = self.node('RBX_MODEL_0')
        self.mesh = self.node('RBX_MESH_0')
        self.builder=RuntimePlaceBuilder(self.root)

    def node(self, ref):
        return next(n for n in self.tree.iter('Item') if n.get('referent') == ref)

    def save(self):
        self.tree.write(self.path,encoding='utf-8',xml_declaration=True)

    def build(self, rows=None, settings=None):
        self.save()
        rows=self.rows if rows is None else rows
        source=self.path.read_bytes()
        meta=self.builder.inspect(rows,settings)
        result=self.builder.prepare(rows,expected_sha=meta['sourceSha256'],snapshot_id=1,catalog_digest='test',settings=settings)
        self.assertEqual(self.path.read_bytes(),source)
        self.assertEqual(Path(result['backupPath']).read_bytes(),source)
        return meta,result,ET.parse(result['runtimePath'])

    def test_solid_and_standard_share_geometry_and_keep_collision(self):
        set_extra(self.model,self.mesh,self.rows[0])
        other=self.node('RBX_MODEL_1'); mesh=self.node('RBX_MESH_1')
        other.find('./Properties/string[@name="Name"]').text='stone_fence_02__00000001'
        mesh.find('./Properties/string[@name="Name"]').text='stone_fence_02'
        mesh.find('./Properties/Content/uri').text='rbxassetid://700'
        self.rows[1].update(slug='stone_fence_02',path='Workspace.Fences.stone_fence_02__00000001',meshId='700')
        self.rows[1]['hierarchy'][0]['name']='stone_fence_02__00000001'
        self.rows[1]['hierarchy'][1]['name']='stone_fence_02'
        settings=copy.deepcopy(DEFAULT_SETTINGS); settings['modes']={'stone_fence_02':'lod2'}
        meta,result,tree=self.build(settings=settings)
        payload=read_manifest(tree)
        self.assertEqual(meta['eligible'],2); self.assertEqual(meta['streamedExtra'],1)
        self.assertEqual(payload['targets'],['stone_fence_02']); self.assertEqual(payload['modes']['stone_fence_02'],'lod2')
        self.assertEqual(len(payload['placements']),2)
        style=payload['placements'][0]['extraSolid']['uniform']
        self.assertEqual(style['material'],'Ice'); self.assertEqual(style['color'],[170/255,187/255,204/255])
        self.assertEqual(style['transparency'],.2); self.assertTrue(style['doubleSided']); self.assertFalse(style['castShadow'])
        self.assertNotIn('extraSolid',payload['placements'][1]); self.assertEqual(result['removedVisualMeshParts'],2)
        self.assertEqual(sum(n.get('class')=='Part' for n in tree.iter('Item')),2)
        self.assertEqual(meta['residentExtra'],[])

    def test_textured_extra_is_preserved_in_same_type_as_standard(self):
        set_extra(self.model,self.mesh,self.rows[0],texture='rbxassetid://123456')
        other=self.node('RBX_MODEL_1'); mesh=self.node('RBX_MESH_1')
        other.find('./Properties/string[@name="Name"]').text='stone_fence_02__00000001'
        mesh.find('./Properties/string[@name="Name"]').text='stone_fence_02'
        mesh.find('./Properties/Content/uri').text='rbxassetid://700'
        self.rows[1].update(slug='stone_fence_02',path='Workspace.Fences.stone_fence_02__00000001',meshId='700')
        self.rows[1]['hierarchy'][0]['name']='stone_fence_02__00000001'; self.rows[1]['hierarchy'][1]['name']='stone_fence_02'
        before=ET.tostring(self.model)
        meta,result,tree=self.build()
        payload=read_manifest(tree)
        self.assertEqual(meta['eligible'],1); self.assertEqual(meta['streamedExtra'],0)
        self.assertEqual(payload['targets'],['stone_fence_02'])
        self.assertEqual(payload['residentExtras'],[{'id':'uuid-0','slug':'stone_fence_02'}])
        self.assertEqual(payload['placements'][0]['id'],'uuid-1')
        self.assertEqual(ET.tostring(next(n for n in tree.iter('Item') if n.get('referent')=='RBX_MODEL_0')),before)
        self.assertEqual(result['removedVisualMeshParts'],1)
        self.assertIn('texture',meta['residentExtra'][0]['reason'])
        self.assertEqual(json.loads(Path(result['reportPath']).read_text())['residentExtra'],meta['residentExtra'])

    def test_only_resident_extra_build_remains_valid(self):
        set_extra(self.model,self.mesh,self.rows[0],texture='rbxassetid://123')
        # Second model is a distinct, unselected type.
        meta,result,tree=self.build(rows=self.rows[:1])
        payload=read_manifest(tree)
        self.assertEqual(meta['eligible'],0); self.assertEqual(payload['targets'],[])
        self.assertEqual(payload['placements'],[]); self.assertEqual(len(payload['residentExtras']),1)
        self.assertEqual(result['removedVisualMeshParts'],0)

    def test_stale_material_and_opaque_texture_keep_saved_visual(self):
        set_extra(self.model,self.mesh,self.rows[0]); self.rows[0]['extraAppearance'][0]['material']='Wood'
        meta,_,tree=self.build()
        self.assertIn('Material differs',meta['residentExtra'][0]['reason'])
        self.assertEqual(len(read_manifest(tree)['placements']),1)
        self.rows[0]['extraAppearance'][0]['material']='Ice'
        content=self.mesh.find('./Properties/Content[@name="TextureContent"]')
        content[0].tag='object'; content[0].text='RBX_UNSUPPORTED'
        meta,_,_=self.build()
        self.assertIn('opaque',meta['residentExtra'][0]['reason'])

    def test_stale_extra_flag_and_bad_geometry_still_block(self):
        set_extra(self.model,self.mesh,self.rows[0]); self.save()
        self.rows[0].pop('appearanceOverride')
        with self.assertRaisesRegex(ValueError,'Extra flag differs from Scan'):
            self.builder.inspect(self.rows)
        self.rows[0]['appearanceOverride']=True
        self.rows[0]['hierarchy'][1]['cframe'][0]+=10
        with self.assertRaisesRegex(ValueError,'transform differs'):
            self.builder.inspect(self.rows)

    def test_multipart_profiles_named_and_uniform(self):
        set_extra(self.model,self.mesh,self.rows[0]); other=copy.deepcopy(self.mesh)
        other.find('./Properties/string[@name="Name"]').text='second'
        evidence=copy.deepcopy(self.rows[0]['extraAppearance'][0]); evidence['name']='second'
        self.rows[0]['extraAppearance'].append(evidence)
        name=lambda n:n.findtext('./Properties/string[@name="Name"]')
        uniform,reason=compile_appearance(self.rows[0],[self.mesh,other],name)
        self.assertIsNone(reason); self.assertIn('uniform',uniform)
        evidence['material']='Wood'; other.find('./Properties/token[@name="Material"]').text='512'
        distinct,reason=compile_appearance(self.rows[0],[self.mesh,other],name)
        self.assertIsNone(reason); self.assertEqual(set(distinct['parts']),{'stone_fence_02','second'})

    def test_actual_lua_contract_and_appearance(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        module=(ROOT/'src/shared/world/ExtraSolidAppearance.luau').read_text().replace('count += 1','count = count + 1')
        contract=(ROOT/'src/shared/world/LocationRuntimeManifestContract.luau').read_text()
        contract='\n'.join(line for line in contract.splitlines() if not line.startswith('local ') or 'require(' not in line and 'game:GetService(' not in line)
        contract=contract.replace('count += 1','count = count + 1').replace('lodParts += 1','lodParts = lodParts + 1')
        code=(ROOT/'system/verify/extra_runtime_m803e.lua').read_text().replace('-- EXTRA_MODULE',module).replace('-- MANIFEST_MODULE',contract)
        with tempfile.TemporaryDirectory() as td:
            path=Path(td)/'test.lua'; path.write_text(code,encoding='utf-8')
            result=subprocess.run([lua,str(path)],capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

if __name__=='__main__': unittest.main()
