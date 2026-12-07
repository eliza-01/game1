"""M775: favorites ordering and independent DoubleSided persistence/Studio transport."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import shutil
import subprocess
import sys
import unittest
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from monster_store import MonsterStore
from services.monster_mesh_appearance import active_textures
from services.studio_asset_sync import StudioAssetSyncService

ANALYSIS = {'meshes':[{'name':'body'},{'name':'eyes'}], 'bones':[{'name':'Root'}], 'boneCount':1, 'meshCount':2}

class MonsterMeshOptions(unittest.TestCase):
    def setUp(self):
        temp=TemporaryDirectory();self.addCleanup(temp.cleanup);self.root=Path(temp.name)
        self.store=MonsterStore(self.root)
        fbx=self.root/'monster.fbx';fbx.write_bytes(b'fbx')
        png=self.root/'body.png';Image.new('RGBA',(4,4),(40,80,120,255)).save(png)
        with patch('monster_store.analyze_character_fbx',return_value=ANALYSIS):
            self.store.register({'nameEn':'Target','modelSourcePath':str(fbx),'texturePaths':[str(png)]})
        with self.store.connect() as db:
            db.execute("UPDATE monsters SET model_asset_id='900',model_published_sha256=model_sha256")
            db.execute("UPDATE monster_textures SET asset_id='10001',published_sha256=sha256")
        self.before=self.store.get('target')
        self.slot=self.before['textures'][0]['slot']

    def save(self,settings):
        return self.store.register({'slug':'target','meshAppearance':settings})

    def test_imported_sidedness_preserves_inherited_textures_and_ids(self):
        options={'body':{'appearanceMode':'imported','doubleSided':True},'eyes':{'appearanceMode':'imported','doubleSided':False}}
        row=self.save(options)
        self.assertEqual(row['meshAppearance'],options)
        self.assertEqual(active_textures(row),self.before['textures'])
        self.assertEqual(MonsterStore(self.root).get('target')['meshAppearance'],options)
        self.assertEqual(row['model_asset_id'],self.before['model_asset_id'])
        self.assertEqual(row['stats'],self.before['stats'])
        with patch('monster_store.create_model_asset') as model,patch('monster_store.create_image_asset') as image,patch('monster_store.update_image_asset') as update:
            self.store.publish('target',{})
            model.assert_not_called();image.assert_not_called();update.assert_not_called()
        self.assertEqual(self.save({})['meshAppearance'],{})

    def test_atlas_sidedness_and_explicit_false_survive_validation(self):
        appearance=dict(appearanceMode='material_atlas',visualMaterial='Metal',visualColor='#123456',alphaEnabled=True,textureSlot=self.slot)
        row=self.save({'body':{**appearance,'doubleSided':False},'eyes':{'appearanceMode':'material'}})
        self.assertEqual(row['meshAppearance']['body'],{**appearance,'doubleSided':False})
        self.assertNotIn('doubleSided',row['meshAppearance']['eyes'])
        self.assertEqual(len(active_textures(row)),1)
        for entry in ({**appearance,'doubleSided':'false'},{**appearance,'doubleSided':None},{'appearanceMode':'imported'}):
            with self.assertRaises(ValueError):self.save({'body':entry})
            self.assertEqual(self.store.get('target'),row)

    def test_studio_contract_requires_explicit_sidedness_confirmation(self):
        self.save({'body':{'appearanceMode':'imported','doubleSided':True},'eyes':{'appearanceMode':'imported','doubleSided':False}})
        calls=[];stats={'appearanceApplied':2,'doubleSidedApplied':2,'applied':2}
        def load(*args,**kwargs):
            calls.append(kwargs['metadata'])
            return {'rigStats':{'baseParts':2,'bones':1,'boneNames':['Root']},'monsterStats':{'textures':dict(stats)}}
        service=StudioAssetSyncService(None,None,self.store,None,load)
        service.sync_monster_to_studio('target')
        meta=calls[-1]
        self.assertTrue(meta['meshAppearance']['body']['doubleSided'])
        self.assertIs(meta['meshAppearance']['eyes']['doubleSided'],False)
        self.assertEqual(meta['textures'][0]['assetId'],'10001')
        del stats['doubleSidedApplied']
        with self.assertRaisesRegex(ValueError,'DoubleSided'):service.sync_monster_to_studio('target')
        plugin=(ROOT/'system/studio-plugin/modules/StudioModelLoadCommands.luau').read_text(encoding='utf-8')
        self.assertIn('applyWeaponTextures(model, inheritedTextures, visualOverrides, true)',plugin)
        self.assertIn('item.mesh.DoubleSided = item.settings.doubleSided',plugin)
        self.assertIn('stats.doubleSidedApplied = sidedApplied',plugin)

    @unittest.skipUnless(shutil.which('node'),'Node not installed')
    def test_picker_and_edit_callbacks(self):
        subprocess.run(['node',str(ROOT/'system/verify/monster_mesh_options_m775.js')],check=True)

if __name__=='__main__':unittest.main()
