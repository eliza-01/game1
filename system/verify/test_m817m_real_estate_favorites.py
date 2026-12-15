"""M817m: global favorite choice is an ordinary scoped Real Estate binding."""
import shutil
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from tempfile import TemporaryDirectory
from PIL import Image
from test_m817l_house_shutter_publication import report
from real_estate.store import RealEstateStore
from api.write_world import route

ROOT = Path(__file__).resolve().parents[2]


class FavoriteHouseMesh(unittest.TestCase):
    def setUp(self):
        temp=TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        self.store=RealEstateStore(self.root)
        self.first=self.variant('walls_01_16x16_atlas.png','111')
        self.second=self.variant('wood_01_16x16_atlas.png','222')
        self.unpublished=self.variant('wood_02_16x16_atlas.png','')
        source=self.root/'house_level2_01.fbx'
        source.write_bytes(b'fixture FBX')
        with patch('real_estate.store.inspect',return_value=report()):
            row=self.store.register({'houseType':'house','level':2,'variant':'01','sourcePath':str(source),
              'textures':{},'textureReferences':{part:f'atlas:{self.first["id"]}' for part in ('frame','door','windows')}})
        self.slug=row['slug']

    def variant(self,name,asset_id):
        path=self.root/name
        Image.new('RGBA',(16,16),'red').save(path)
        variant=self.store.atlases.register_file(str(path))
        if asset_id:
            with self.store.atlases.connect() as db:
                db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=source_sha256 WHERE id=?',(asset_id,variant['id']))
        return variant

    def test_favorite_direct_selection_uses_shared_api_without_publication(self):
        registry = self.store.atlases
        registry.set_favorite(self.second['id'], True)
        registry.set_favorite(self.unpublished['id'], True)
        refs = {r['id']: r for r in self.store.texture_references()}
        self.assertTrue(refs[self.second['id']]['favorite'])
        self.assertTrue(refs[self.second['id']]['current'])
        self.assertFalse(refs[self.unpublished['id']]['current'])
        before = self.store.get(self.slug)
        deps = dict.fromkeys(('deco_layouts locations monster_spawns npc_place_spawn '
            'npc_register_spawn npc_spawns options_store publication_credentials '
            'request_active_studio_save run_timeline_editor_bridge sync_monster_to_studio timelines').split())
        deps.update(location_assets=SimpleNamespace(atlases=registry), real_estate=self.store)
        payload = {'consumerType':'real_estate', 'slug':self.slug, 'part':'windows',
                   'action':'select', 'variantId':self.second['id'],
                   'expectedRevision':before['textures']['windows']['atlasBindingRevision']}
        with patch('services.texture_atlas_registry.create_image_asset') as upload, \
             patch('real_estate.store.create_model_asset') as model:
            status, result = route('/api/texture-atlases/consumer-choice',lambda:payload,deps)
            self.assertEqual(status,200,result)
            self.assertTrue(result['studioSyncRequired'])
            upload.assert_not_called()
            model.assert_not_called()
        after=self.store.get(self.slug)
        self.assertEqual(after['textures']['windows']['assetId'],'222')
        self.assertEqual(after['textures']['frame'],before['textures']['frame'])
        self.assertEqual(after['textures']['door'],before['textures']['door'])
        self.assertEqual(after['rigAssets'],before['rigAssets'])
        registry.set_favorite(self.second['id'], False)
        self.assertEqual(self.store.get(self.slug)['textures']['windows']['assetId'],'222')
        bad={**payload,'variantId':self.unpublished['id'],'expectedRevision':after['textures']['windows']['atlasBindingRevision']}
        status,_=route('/api/texture-atlases/consumer-choice',lambda:bad,deps)
        self.assertEqual(status,400)


    def test_full_fbx_replace_can_reuse_favorite_for_one_mesh(self):
        registry=self.store.atlases
        registry.set_favorite(self.second['id'],True)
        before=self.store.get(self.slug)
        replacement=self.root/'replacement.fbx'
        replacement.write_bytes(b'changed FBX')
        with patch('real_estate.store.inspect',return_value=report()), \
             patch.object(registry,'adopt_file',side_effect=AssertionError('unexpected image adoption')), \
             patch('services.texture_atlas_registry.create_image_asset') as upload:
            after=self.store.register({'existingSlug':self.slug,'houseType':'house','level':2,'variant':'01',
                'sourcePath':str(replacement),'textures':{},
                'textureReferences':{'windows':f'atlas:{self.second["id"]}'}})
            upload.assert_not_called()
        self.assertNotEqual(before['model_sha256'],after['model_sha256'])
        self.assertEqual(after['textures']['windows']['assetId'],'222')
        for part in ('frame','door'):
            self.assertEqual(after['textures'][part]['assetId'],'111')


class FavoriteHouseMeshUi(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'),'Node required')
    def test_actual_shared_renderer_and_selection_callback(self):
        result=subprocess.run(['node',str(ROOT/'system/verify/real_estate_favorites_m817m.js')],
                              capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_house_mesh_enables_shared_quick_selector(self):
        source=(ROOT/'system/control-center/static/real-estate-mesh-workflow.js').read_text()
        self.assertIn('quickFavorites:true',source)
