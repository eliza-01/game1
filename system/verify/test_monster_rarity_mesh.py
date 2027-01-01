"""Rarity Mesh appearance: material-only and mixed rigs, existing IDs only."""
import unittest
import json
from unittest.mock import patch
from PIL import Image
from test_m760_evolution_drafts import EvolutionDrafts
from services import monster_evolution as evolution
from api import write_actors

class RarityMesh(unittest.TestCase):
    setUp=EvolutionDrafts.setUp
    def make_mandragora(self):
        f=self.root/'mandragora.fbx';f.write_bytes(b'fbx')
        with patch('monster_store.analyze_character_fbx',return_value={'meshes':[{'name':n} for n in ('root','flower','leaves','rig_carrier')]}):
            self.store.register({'nameEn':'Mandragora','modelSourcePath':str(f)})
        with self.store.connect() as db:
            db.execute("UPDATE monsters SET model_asset_id='789',model_published_sha256=model_sha256 WHERE slug='mandragora'")
        self.store.export()
    def save(self,tier,mesh,rev=0,base='mandragora'):
        return evolution.save_mesh_profile(self.store,{'baseMonsterId':base,'baseRevision':self.store.get(base)['revision'],
            'tier':tier,'expectedRevision':rev,'meshAppearance':mesh})
    def projection(self):
        text=(self.root/'src/server/monster/MonsterTintRegistry.luau').read_text()
        return json.loads(text.split('JSONDecode([==[',1)[1].split(']==])')[0])['meshProfiles']
    def test_textureless_mixed_independent_and_reset(self):
        self.make_mandragora()
        before=self.store.get('mandragora')
        material={'appearanceMode':'material','visualMaterial':'Rock','visualColor':'#FFC183'}
        leaves={'appearanceMode':'material_atlas','visualMaterial':'SmoothPlastic','visualColor':'#FF97F6',
                'textureSlot':'legacy:guardian:body:456','alphaEnabled':True,'doubleSided':True}
        with patch('monster_store.create_model_asset') as model,patch('monster_store.create_image_asset') as image:
            self.assertTrue(self.save('common',{'root':material})['ready'])
            self.assertTrue(self.save('hero',{'root':{**material,'visualColor':'#AA0011'},'leaves':leaves})['ready'])
            model.assert_not_called();image.assert_not_called()
        profiles=self.projection()['mandragora']
        self.assertEqual(profiles['common']['meshes']['root']['visualColor'],'#FFC183')
        self.assertEqual(profiles['hero']['meshes']['leaves']['assetId'],'456')
        self.assertEqual(profiles['hero']['meshCount'],3)
        self.assertNotIn('flower',profiles['hero']['meshes'])
        self.assertEqual(self.store.get('mandragora'),before)
        with self.assertRaisesRegex(ValueError,'stale rarity'):self.save('hero',{},0)
        self.assertEqual(self.save('hero',{},1)['status'],'BASE')
        self.assertNotIn('hero',self.projection()['mandragora'])
        self.assertIn('common',evolution.catalog(self.store,'mandragora')['bases'][0]['meshProfiles'])
    def test_shared_atlas_registered_and_stale(self):
        self.make_mandragora()
        file=self.root/'leaves_4x4_atlas.png';Image.new('RGBA',(4,4),(1,2,3,155)).save(file)
        variant=self.store.atlases.register_file(str(file))
        with self.store.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET published_id='765',published_sha256=source_sha256 WHERE id=?",(variant['id'],))
        leaves={'appearanceMode':'material_atlas','visualMaterial':'SmoothPlastic','visualColor':'#FF97F6',
                'textureSlot':f"shared:{variant['id']}:765",'alphaEnabled':True}
        saved=self.save('rare',{'leaves':leaves})
        self.assertTrue(saved['ready'])
        self.assertEqual(self.projection()['mandragora']['rare']['meshes']['leaves']['assetId'],'765')
        self.assertEqual(self.store.atlases.binding('monster_rarity_mesh','mandragora|rare|leaves')['variant_id'],variant['id'])
        with self.assertRaises(ValueError):self.save('hero',{'leaves':{**leaves,'textureSlot':f"shared:{variant['id']}:999"}})
        with self.store.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET published_id=NULL WHERE id=?",(variant['id'],))
        self.store.export()
        self.assertEqual(self.projection()['mandragora']['rare']['meshes'],{})
        self.assertIn('choose a current published atlas',self.projection()['mandragora']['rare']['review'])
        self.assertEqual(evolution.catalog(self.store,'mandragora')['bases'][0]['meshProfiles']['rare']['status'],'REVIEW')
    def test_validation_api(self):
        self.make_mandragora()
        material={'appearanceMode':'material','visualMaterial':'Rock','visualColor':'#FF0000'}
        payload={'baseMonsterId':'mandragora','baseRevision':self.store.get('mandragora')['revision'],
           'tier':'rare','expectedRevision':0,'meshAppearance':{'rig_carrier':material}}
        self.assertEqual(write_actors.route('/api/monster-evolution/mesh',lambda:payload,{'monsters':self.store})[0],400)
        payload['meshAppearance']={'root':material}
        self.assertEqual(write_actors.route('/api/monster-evolution/mesh',lambda:payload,{'monsters':self.store})[0],200)

if __name__=='__main__':unittest.main()
