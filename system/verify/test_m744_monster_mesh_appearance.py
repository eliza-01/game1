"""M744 offline authoring and Studio sync contracts (no cloud / Studio required)."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from monster_store import MonsterStore
from services import mesh_visual_appearance, monster_mesh_appearance
from services.studio_asset_sync import StudioAssetSyncService

ANALYSIS = {'meshes':[{'name': n} for n in ('armor','grass','neon','void','wood','rig_carrier')],
            'meshCount':6,'boneCount':1,'bones':[{'name':'Root'}]}


def native(material='Wood',color='#aa7722'):
    return dict(appearanceMode='material',visualMaterial=material,visualColor=color,alphaEnabled=False)


def atlas(slot='body',alpha=False):
    return dict(appearanceMode='material_atlas',visualMaterial='Metal',visualColor='#ABCD12',alphaEnabled=alpha,textureSlot=slot)


class MonsterAppearance(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.store = MonsterStore(self.root)
        self.fbx = self.root/'source.fbx'; self.fbx.write_bytes(b'fbx')
        self.png = self.root/'body.png'; self.png.write_bytes(b'png')
        self.unused = self.root/'unused.png'; self.unused.write_bytes(b'png')
        with patch('monster_store.analyze_character_fbx',return_value=ANALYSIS):
            self.assertEqual(self.store.inspect_fbx(str(self.fbx))['meshParts'],['armor','grass','neon','void','wood'])
            self.store.register({'nameEn':'Guardian','modelSourcePath':str(self.fbx),'texturePaths':[str(self.png),str(self.unused)]})
        with self.store.connect() as db:
            db.execute("UPDATE monsters SET model_asset_id='123',model_published_sha256=model_sha256")
            db.execute("UPDATE monster_textures SET asset_id='456',published_sha256=sha256 WHERE slot='body'")

    def save(self,settings):
        return self.store.register({'slug':'guardian','meshAppearance':settings})

    def test_persistence_shared_palette_and_ids(self):
        self.assertEqual(self.store.options()['visualMaterials'],mesh_visual_appearance.options())
        self.assertEqual(self.store.get('guardian')['meshAppearance'],{})
        old=self.store.get('guardian')
        settings={'wood':native(),'grass':native('Grass','#123456'),'neon':native('Neon','#ff6600')}
        saved=self.save(settings)
        self.assertEqual(saved['meshAppearance']['wood']['visualColor'],'#AA7722')
        self.assertEqual(saved['meshAppearance']['neon']['visualMaterial'],'Neon')
        self.assertEqual(saved['model_asset_id'],old['model_asset_id'])
        self.assertEqual(saved['model_sha256'],old['model_sha256'])
        self.assertEqual(saved['textures'],old['textures'])
        self.assertEqual(MonsterStore(self.root).get('guardian')['meshAppearance'],saved['meshAppearance'])
        self.assertEqual(self.store.register({'slug':'guardian','nameRu':'Страж'})['meshAppearance'],saved['meshAppearance'])
        self.assertEqual(self.save({})['meshAppearance'],{})

    def test_validation_no_partial_save(self):
        self.save({'wood':native()})
        old=self.store.get('guardian')
        for settings in ({'unknown':native()},{'rig_carrier':native()},{'wood':native('Water')},{'wood':native('ForceField')},{'wood':native(color='bad')},{'wood':atlas('missing')},{'wood':{**native(),'alphaEnabled':True}}):
            with self.subTest(settings=settings),self.assertRaises(ValueError):
                self.save(settings)
        self.assertEqual(self.store.get('guardian'),old)

    def test_material_only_and_mixed_no_unused_publication(self):
        settings={name:native() for name in ('armor','grass','neon','void','wood')}
        row=self.save(settings)
        self.assertEqual(row['status'],'PUBLISHED')
        self.assertEqual(monster_mesh_appearance.active_textures(row),[])
        with patch('monster_store.create_model_asset') as model,patch('monster_store.create_image_asset') as image,patch('monster_store.update_image_asset') as update:
            self.store.publish('guardian',{})
            model.assert_not_called(); image.assert_not_called(); update.assert_not_called()
        settings['armor']=atlas(alpha=True)
        row=self.save(settings)
        self.assertEqual(row['status'],'PUBLISHED')
        self.assertEqual([t['slot'] for t in monster_mesh_appearance.active_textures(row)],['body'])
        self.assertEqual(row['meshAppearance']['armor']['alphaEnabled'],True)
        self.assertEqual(len(row['textures']),2)
        self.assertEqual(len(monster_mesh_appearance.active_textures(self.save({'wood':native()}))),2)

    def test_sync_exact_overrides_and_legacy_safety(self):
        settings={name:native() for name in ('armor','grass','neon','void','wood')}
        settings['armor']=atlas(alpha=True)
        self.save(settings)
        calls=[]
        def load(*args,**kwargs):
            calls.append(kwargs['metadata'])
            return {'rigStats':{'baseParts':6,'bones':1,'boneNames':['Root']},'monsterStats':{'textures':{'appearanceApplied':5,'applied':0}}}
        service=StudioAssetSyncService(None,None,self.store,None,load)
        service.sync_monster_to_studio('guardian')
        self.assertTrue(calls[0]['explicitMonsterAppearance'])
        self.assertEqual([t['slot'] for t in calls[0]['textures']],['body'])
        self.assertEqual(calls[0]['meshAppearance']['armor']['textureSlot'],'body')
        self.assertEqual(calls[0]['meshAppearance']['wood']['appearanceMode'],'material')
        with self.store.connect() as db:
            db.execute("UPDATE monster_textures SET published_sha256='old' WHERE slot='body'")
        with self.assertRaisesRegex(ValueError,'Publish the selected'):
            service.sync_monster_to_studio('guardian')
        self.assertEqual(len(calls),1)
        self.save({n:native() for n in settings})
        service.sync_monster_to_studio('guardian')
        self.assertEqual(calls[-1]['textures'],[])
        service._load_model=lambda *a,**k: {'rigStats':{'baseParts':6,'bones':1,'boneNames':['Root']},'monsterStats':{'textures':{'appearanceApplied':4}}}
        with self.assertRaisesRegex(ValueError,'every monster mesh'):
            service.sync_monster_to_studio('guardian')

    def test_reimport_prunes_disappeared_meshes_without_guessing(self):
        self.save({'wood':native(),'armor':native('Metal')})
        revised={**ANALYSIS,'meshes':[{'name':'wood'},{'name':'new_mesh'}]}
        fbx=self.root/'next.fbx';fbx.write_bytes(b'new')
        with patch('monster_store.analyze_character_fbx',return_value=revised):
            row=self.store.register({'slug':'guardian','modelSourcePath':str(fbx)})
        self.assertEqual(list(row['meshAppearance']),['wood'])
        self.assertEqual(row['model_asset_id'],'123')
        self.assertEqual(row['status'],'UPDATE_AVAILABLE')

    def test_lod_fingerprint_and_capture_require_current_appearance(self):
        from services.mnpc_lod_resource import MnpcLodResource
        from services.mnpc_lod_capture import validate_capture
        row=self.save({n:native() for n in ('armor','grass','neon','void','wood')})
        resource=object.__new__(MnpcLodResource)
        old,full=resource._full('monster',row)
        row=self.save({**row['meshAppearance'],'wood':native('Grass','#123456')})
        new,full=resource._full('monster',row)
        self.assertNotEqual(old,new)
        self.assertEqual(full['textures'],[])
        frame=[0,0,0,1,0,0,0,1,0,0,0,1]
        capture={'animationId':'543','clipId':'idle','weaponSet':'','pose':{'mode':'authored_keyframe','duration':2,'time':1,'animatedBones':1},
                 'meshes':[dict(path='body/wood',owner='body',meshId='400',textureId='',colorMap='',normalMap='',roughnessMap='',metalnessMap='',frame=frame,size=[1,1,1],meshSize=[1,1,1],color=[1,1,1],material='Wood',transparency=0)],
                 'bones':[dict(path='body/wood/Root',owner='body',name='Root',rest=frame,posed=frame,localTransform=frame)]}
        clips=[{'assetId':'543','clipId':'idle','weaponSet':''}]
        with self.assertRaisesRegex(ValueError,'appearance is stale'):
            validate_capture(capture,full,clips)
        capture['meshes'][0].update(material='Grass',color=[18/255,52/255,86/255])
        validate_capture(capture,full,clips)

    def test_shared_binder_runs_before_existing_rig_replacement(self):
        source=(ROOT/'system/studio-plugin/modules/StudioModelLoadCommands.luau').read_text()
        self.assertIn('StudioTextureAppearance.ApplyVisual(item.mesh, item.settings, item.uri)',source)
        place=source.split('local function placeMonsterRig',1)[1].split('local function placeWeaponModel',1)[0]
        self.assertLess(place.index('applyMonsterAppearance(importedRig'),place.index('previousRig.Name ='))
        self.assertIn('duplicate[name]',source)
        runtime=(ROOT/'src/server/actor/MnpcVisualRig.luau').read_text()
        self.assertIn('local staged = template:Clone()',runtime)

if __name__=='__main__': unittest.main()
