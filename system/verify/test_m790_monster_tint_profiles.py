"""M790: authoring profiles, migration, independent switches and saved preview evidence."""
from copy import deepcopy
from io import BytesIO
from pathlib import Path
import base64
import unittest
from urllib.parse import urlparse
from unittest.mock import patch
from PIL import Image
import test_m760_evolution_drafts as m760
from test_m761_tint_lab_integration import PARAMETERS

ROOT = Path(__file__).resolve().parents[2]
evolution = m760.evolution


class TintProfiles(unittest.TestCase):
    setUp = m760.EvolutionDrafts.setUp

    def payload_for(self, tier='common', **kw):
        payload=deepcopy(self.payload)
        payload['tier']=tier
        payload['appearance']['processorVersion']='tint-lab-v4-exact'
        payload['appearance']['atlases']['body']['parameters']=dict(PARAMETERS)
        payload.update(kw)
        return payload

    def test_six_independent_profiles_and_original_unchanged(self):
        before=self.store.get('guardian')
        registry=self.root/'src/shared/monster/MonsterRegistry.luau'
        before_registry=registry.read_bytes()
        with patch('monster_store.create_model_asset') as model, patch('monster_store.create_image_asset') as image:
            for i,tier in enumerate(evolution.PROFILES):
                payload=self.payload_for(tier,enabled=i%2==0)
                payload['appearance']['atlases']['body']['parameters']['hue']=i*30
                saved=evolution.save(self.store,payload)
                self.assertEqual(saved['variantId'],'guardian_'+tier)
                self.assertEqual(saved['enabled'],i%2==0)
                self.assertFalse(saved['runtimeReady'])
                self.assertEqual(saved['status'],'DRAFT')
            model.assert_not_called();image.assert_not_called()
        catalog=evolution.catalog(self.store)
        self.assertEqual(catalog['profiles'],['common','uncommon','rare','mystic','immortal','hero'])
        self.assertEqual(len(catalog['items']),6)
        by_tier={r['tier']:r for r in catalog['items']}
        self.assertEqual(by_tier['hero']['appearance']['atlases']['body']['parameters']['hue'],150)
        self.assertEqual(by_tier['common']['appearance']['atlases']['body']['parameters']['hue'],0)
        self.assertEqual(self.store.get('guardian'),before)
        self.assertEqual(self.store.list(),[before])
        self.assertEqual(registry.read_bytes(),before_registry)

    def test_saved_thumbnails_are_bounded_exact_rgba_and_toggle_preserves_them(self):
        payload=self.payload_for(enabled=True,previews={'456':{'width':2,'height':1,'before':'ff0000ff00ff0080','after':'0000ffffffffff00'}})
        saved=evolution.save(self.store,payload)
        self.assertEqual(saved['previewCount'],1)
        self.assertNotIn('previews',saved)
        catalog=evolution.catalog(self.store,'guardian',True)
        row=catalog['items'][0]
        for side,expected in [('before',[(255,0,0,255),(0,255,0,128)]),('after',[(0,0,255,255),(255,255,255,0)])]:
            encoded=row['previews']['456'][side].split(',',1)[1]
            with Image.open(BytesIO(base64.b64decode(encoded))) as im:
                self.assertEqual(im.size,(2,1)); self.assertEqual([im.getpixel((x,0)) for x in range(2)],expected)
        update={'variantId':saved['variantId'],'expectedRevision':1,'enabled':False}
        status,result=m760.write_actors.route('/api/monster-evolution/enabled',lambda:update,{'monsters':self.store})
        self.assertEqual(status,200);self.assertEqual(result['revision'],2);self.assertFalse(result['enabled'])
        self.assertEqual(result['appearance'],saved['appearance'])
        self.assertEqual(evolution.catalog(self.store,'guardian',True)['items'][0]['previews'],row['previews'])
        with self.assertRaisesRegex(ValueError,'stale revision'):
            evolution.set_enabled(self.store,update)
        self.assertEqual(evolution.set_enabled(self.store,{**update,'expectedRevision':2})['revision'],2)
        self.assertTrue(evolution.set_enabled(self.store,{**update,'expectedRevision':2,'enabled':True})['enabled'])
        payload.update(expectedRevision=3,enabled=True)
        self.assertEqual(evolution.save(self.store,payload)['revision'],3)

    def test_no_thumbnail_for_changed_recipe_without_new_capture(self):
        payload=self.payload_for(enabled=True,previews={'456':{'width':1,'height':1,'before':'ffffffff','after':'ff00ffff'}})
        evolution.save(self.store,payload)
        del payload['previews'];payload['expectedRevision']=1
        self.assertEqual(evolution.save(self.store,payload)['previewCount'],1)
        payload['appearance']['atlases']['body']['parameters']['hue']=45
        self.assertEqual(evolution.save(self.store,payload)['previewCount'],0)

    def test_invalid_preview_and_flags_are_atomic(self):
        good={'width':1,'height':1,'before':'ffffffff','after':'ffffffff'}
        for previews in ({'999':good},{'456':{**good,'width':97}},{'456':{**good,'width':True}},{'456':{**good,'after':'zzzzzzzz'}},{'456':{**good,'after':'ff'}},[],'bad'):
            with self.subTest(previews=previews),self.assertRaises(ValueError):
                evolution.save(self.store,self.payload_for(enabled=True,previews=previews))
        for enabled in (0,1,'true',None):
            with self.assertRaisesRegex(ValueError,'boolean'):
                evolution.save(self.store,self.payload_for(enabled=enabled))
        self.assertEqual(evolution.catalog(self.store)['items'],[])

    def test_stale_source_can_disable_but_not_enable_and_rebase_requires_save(self):
        saved=evolution.save(self.store,self.payload_for(enabled=True))
        with self.store.connect() as db:
            db.execute("UPDATE monster_textures SET asset_id='999',revision=revision+1")
        old=evolution.catalog(self.store)['items'][0]
        self.assertEqual(old['status'],'REVIEW');self.assertFalse(old['canEnable'])
        toggle={'variantId':saved['variantId'],'expectedRevision':1,'enabled':False}
        disabled=evolution.set_enabled(self.store,toggle)
        self.assertFalse(disabled['enabled']);self.assertEqual(disabled['appearance'],saved['appearance'])
        with self.assertRaisesRegex(ValueError,'review'):
            evolution.set_enabled(self.store,{**toggle,'expectedRevision':2,'enabled':True})
        current=evolution.catalog(self.store)['bases'][0]
        payload=self.payload_for(enabled=True,expectedRevision=2,baseRevision=current['baseRevision'])
        payload['appearance']['atlases']['body']['source']=current['sources']['body']
        self.assertTrue(evolution.save(self.store,payload)['canEnable'])

    def test_exact_neutral_and_legacy_review_state(self):
        neutral=self.payload_for()
        neutral['appearance']['atlases']['body']['parameters']={**PARAMETERS,**evolution.NEUTRAL,'poster':1,'threshold':-.1}
        self.assertEqual(evolution.save(self.store,neutral)['adjustedSlots'],0)
        legacy=evolution.save(self.store,self.payload)
        self.assertFalse(legacy['canEnable']);self.assertIsNone(legacy['adjustedSlots'])
        self.assertEqual(legacy['status'],'DRAFT')
        self.assertFalse(evolution.set_enabled(self.store,{'variantId':legacy['variantId'],'expectedRevision':1,'enabled':False})['enabled'])

    def test_old_schema_migrates_existing_rows_exactly_once(self):
        saved=evolution.save(self.store,self.payload_for('rare'))
        with self.store.connect() as db:
            row=tuple(db.execute('SELECT variant_id,base_slug,tier,revision,appearance_json,source_signature,updated_at FROM monster_evolution_drafts').fetchone())
            db.execute('DROP TABLE monster_evolution_drafts')
            db.execute("""CREATE TABLE monster_evolution_drafts(variant_id TEXT PRIMARY KEY,base_slug TEXT NOT NULL,
            tier TEXT NOT NULL CHECK(tier IN ('hard','rare','mystic','immortal','hero')),revision INTEGER NOT NULL,
            appearance_json TEXT NOT NULL,source_signature TEXT NOT NULL,updated_at REAL NOT NULL,UNIQUE(base_slug,tier))""")
            db.execute('INSERT INTO monster_evolution_drafts VALUES(?,?,?,?,?,?,?)',row)
            evolution.init(db);evolution.init(db)
            result=tuple(db.execute('SELECT variant_id,base_slug,tier,revision,appearance_json,source_signature,updated_at,enabled,preview_json FROM monster_evolution_drafts').fetchone())
            self.assertEqual(result,row+(1,'{}'))
        self.assertEqual(evolution.catalog(self.store)['items'][0],saved)
        self.assertEqual(evolution.save(self.store,self.payload_for())['tier'],'common')

    def test_filtered_api_only_exposes_previews_for_selected_base(self):
        evolution.save(self.store,self.payload_for(previews={'456':{'width':1,'height':1,'before':'ffffffff','after':'ffffffff'}}))
        deps={'monsters':self.store}
        def read(query): return m760.read_catalog.route(urlparse('/api/monster-evolution'+query),deps,lambda:{})[1]
        self.assertNotIn('previews',read('?previews=1')['items'][0])
        self.assertIn('previews',read('?base=guardian&previews=1')['items'][0])
        self.assertEqual(read('?base=missing&previews=1')['items'],[])
        self.assertEqual(read('?base=missing&previews=1')['bases'],[])

    def test_studio_and_asset_manager_use_shared_contract_and_existing_processor(self):
        plugin=ROOT/'system/studio-plugin/modules'
        lab=(plugin/'StudioMonsterTintLab.luau').read_text(encoding='utf-8')
        registration=(plugin/'StudioMonsterEvolutionRegistration.luau').read_text(encoding='utf-8')
        for marker in ('profileInfo.profiles[index]','Preview recipe','Save profile','profileDirty()','registry.coverage','Discard / reload','lastRenderParams','registry.setEnabled','pixelTransform(entry,p,abortIfNeeded)'):
            self.assertIn(marker,lab)
        for marker in ('previewSamples(entries)','pixel(entry.original,offset)','pixel(entry.scratch,offset)','math.min(4,#sorted)','96/math.max','expectedRevision=snapshot.revision','previews=previewSamples(entries)','?base=','/enabled','profiles=catalog.profiles'):
            self.assertIn(marker,registration)
        self.assertNotIn('CreateAssetAsync',registration)
        static=ROOT/'system/control-center/static'
        html=(static/'index.html').read_text(encoding='utf-8')
        js=(static/'monster-tint-profiles.js').read_text(encoding='utf-8')
        self.assertIn('monster-tint-profiles.js?v=shared-tier-palette-1',html)
        self.assertIn('monster-tint-profiles.css?v=shared-tier-palette-1',html)
        self.assertIn('data-mtp-toggle',js)
        self.assertIn('catalog?.profiles',js)
        self.assertIn('expectedRevision:row.revision',js)
        self.assertIn('&previews=1',js)

if __name__=='__main__': unittest.main()
