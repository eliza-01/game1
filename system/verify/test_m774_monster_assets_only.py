"""M774: model-only form, explicit shared slots and immutable published reuse."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import hashlib
import json
import sys
import unittest
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from monster_store import MonsterStore
from services.studio_asset_sync import StudioAssetSyncService

ANALYSIS = {'meshes':[{'name':'body'},{'name':'eyes'}], 'bones':[{'name':'Root'}], 'boneCount':1, 'meshCount':2}

def appearance(slot):
    return dict(appearanceMode='material_atlas',visualMaterial='Plastic',visualColor='#FFFFFF',alphaEnabled=False,textureSlot=slot)


class MonsterAssetsOnly(unittest.TestCase):
    def setUp(self):
        temp=TemporaryDirectory();self.addCleanup(temp.cleanup);self.root=Path(temp.name)
        self.store=MonsterStore(self.root)
        self.fbx=self.root/'monster.fbx';self.fbx.write_bytes(b'fbx')
        self.png=self.root/'body_01_4x4_atlas.png';Image.new('RGBA',(4,4),(40,80,120,255)).save(self.png)
        with patch('monster_store.analyze_character_fbx',return_value=ANALYSIS):
            self.store.register({'nameEn':'Source','modelSourcePath':str(self.fbx),'texturePaths':[str(self.png)]})
            self.store.register({'nameEn':'Target','modelSourcePath':str(self.fbx), 'stats':{'MaxHP':987,'Damage':32}, 'behavior':{'aggressive':True,'riseFromGround':True,'attackRadiusStuds':14}})
        with self.store.connect() as db:
            db.execute("UPDATE monsters SET model_asset_id='900',model_published_sha256=model_sha256")
            db.execute("UPDATE monster_textures SET asset_id='10001',published_sha256=sha256 WHERE monster_slug='source'")
        self.slot=self.store.get('source')['textures'][0]['slot']

    def select_legacy(self):
        return self.store.register({'slug':'target','meshAppearance':{'body':appearance(f'legacy:source:{self.slot}:10001')}})

    def test_existing_stats_behavior_and_ids_preserved(self):
        before=self.store.get('target')
        row=self.select_legacy()
        for field in ('stats','behavior','model_asset_id','model_sha256','model_published_sha256'):
            self.assertEqual(row[field],before[field])
        self.assertEqual(row['status'],'PUBLISHED')
        self.assertEqual(self.store.get('source')['textures'][0]['asset_id'],'10001')
        self.assertEqual(row['textures'][0]['asset_id'],'10001')
        slot=row['meshAppearance']['body']['textureSlot']
        self.assertEqual(slot,row['textures'][0]['slot'])
        self.assertEqual(len(self.store.atlases.catalog()),1)
        self.assertIn('10001',(self.root/'src/shared/monster/MonsterRegistry.luau').read_text(encoding='utf-8'))
        self.assertEqual(MonsterStore(self.root).get('target'),row)
        with patch('monster_store.create_model_asset') as model,patch('monster_store.create_image_asset') as image,patch('monster_store.update_image_asset') as update:
            self.store.publish('target',{})
            model.assert_not_called();image.assert_not_called();update.assert_not_called()

    def test_shared_library_selection_and_rebind(self):
        row=self.select_legacy();old=row['textures'][0];vid=old['sharedAtlasVariantId']
        new=self.root/'new_01_4x4_atlas.png';Image.new('RGB',(4,4),(1,2,3)).save(new)
        v=self.store.atlases.index_existing_published_image(source_path=new.name,atlas_key='new_01',published_id='10002',expected_sha256=hashlib.sha256(new.read_bytes()).hexdigest())
        row=self.store.register({'slug':'target','meshAppearance':{'body':appearance(old['slot']),'eyes':appearance(f"shared:{v['id']}:10002")}})
        self.assertEqual({t['asset_id'] for t in row['textures']},{'10001','10002'})
        plan=self.store.atlases.retirement_plan(vid)
        self.assertEqual(plan['consumers'][0]['consumer_type'],'monster_texture')
        self.store.atlases.retire_variant(vid,token=plan['token'],replacement_variant_id=v['id'])
        row=self.store.get('target');self.assertEqual(row['meshAppearance']['body']['textureSlot'],old['slot'])
        self.assertEqual([t['asset_id'] for t in row['textures']],['10002','10002'])
        self.store.register({'slug':'target','meshAppearance':{}})
        self.assertEqual(self.store.get('target')['textures'],[])
        self.assertEqual(self.store.atlases.consumers(v['id']),[])

    def test_sync_metadata_explicit_only_and_revision(self):
        row=self.select_legacy();texture=row['textures'][0];captured=[]
        def load(*args,**kwargs):
            captured.append(kwargs['metadata'])
            return {'rigStats':{'baseParts':2,'bones':1,'boneNames':['Root']},'monsterStats':{'textures':{'appearanceApplied':1,'applied':0}}}
        sync=StudioAssetSyncService(None,None,self.store,None,load)
        sync.sync_monster_to_studio('target')
        self.assertTrue(captured[0]['textures'][0]['explicitOnly'])
        self.assertEqual(captured[0]['textures'][0]['assetId'],'10001')
        self.assertEqual(self.store.atlases.binding('monster_texture',texture['id'])['synced_revision'],texture['revision'])
        plugin=(ROOT/'system/studio-plugin/modules/StudioModelLoadCommands.luau').read_text(encoding='utf-8')
        self.assertIn('applyWeaponTextures(model, inheritedTextures, visualOverrides, true)',plugin)
        self.assertIn('if texture.explicitOnly ~= true then',plugin)

    def test_stale_selection_no_monster_change_and_deletion_cleanup(self):
        row=self.select_legacy();texture=row['textures'][0]
        for slot in ('shared:999999:10001',f"shared:{texture['sharedAtlasVariantId']}:10009",f'legacy:source:{self.slot}:999'):
            with self.subTest(slot=slot),self.assertRaises(ValueError):
                self.store.register({'slug':'target','meshAppearance':{'body':appearance(slot)}})
            self.assertEqual(self.store.get('target'),row)
        self.store.delete('target')
        self.assertEqual(self.store.atlases.consumers(texture['sharedAtlasVariantId']),[])
        self.assertEqual(self.store.get('source')['textures'][0]['asset_id'],'10001')

    def test_shared_variant_not_updated_via_legacy_source(self):
        self.select_legacy()
        Image.new('RGBA',(4,4),(255,0,0,255)).save(self.png)
        self.store.register({'slug':'source','texturePaths':[str(self.png)]})
        with patch('monster_store.update_image_asset') as update:
            with self.assertRaisesRegex(ValueError,'Atlas Registry'):
                self.store.publish('source',{})
            update.assert_not_called()

    def test_ui_is_assets_only(self):
        html=(ROOT/'system/control-center/static/index.html').read_text(encoding='utf-8').split('<div id="monsters-view"',1)[1].split('<div id="npcs-view"',1)[0]
        js=(ROOT/'system/control-center/static/monster-assets.js').read_text(encoding='utf-8')
        register=js.split('async function monsterRegister()',1)[1].split('async function monsterPublish(',1)[0]
        self.assertNotIn('monster-stat-',html);self.assertNotIn('monster-behavior-',html)
        self.assertNotIn('stats:',register);self.assertNotIn('behavior:',register)
        self.assertIn("request('/api/texture-atlases')",js)
        self.assertIn('id="npc-stat-hp"',(ROOT/'system/control-center/static/index.html').read_text(encoding='utf-8'))

if __name__=='__main__':unittest.main()
