"""Shared atlas review/commit, no-cloud rollback, and impact guard regressions."""
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import TestCase, mock
import sys
from PIL import Image
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.atlas_revision_review import AtlasRevisionReview
from api.write_world import route
from location_asset_store import LocationAssetStore


class AtlasRevisionM817J(TestCase):
    def setUp(self):
        temp=TemporaryDirectory();self.addCleanup(temp.cleanup)
        self.root=Path(temp.name);self.loc=LocationAssetStore(self.root);self.registry=self.loc.atlases
        self.file=self.root/'test_64x64_atlas.png';Image.new('RGB',(64,64),'red').save(self.file)
        self.vid=self.registry.register_file(str(self.file))['id']
        self.creds={'apiKey':'fake','creatorType':'User','creatorId':'1'}
        with self.cloud(111)[0],self.cloud(111)[1]:
            self.registry.ensure_published(self.vid,self.creds,'test')
        self.registry.bind('real_estate','house:house',self.vid)
        self.registry.bind('location_asset','prop',self.vid)
        self.review=AtlasRevisionReview(self.registry)
        self.new=self.root/'new.png';Image.new('RGB',(64,64),'blue').save(self.new)

    def cloud(self,asset):
        return (mock.patch('services.texture_atlas_registry.create_image_asset',return_value='operations/test'),
            mock.patch('services.texture_atlas_registry.wait_for_operation',return_value=SimpleNamespace(asset_id=str(asset),operation_path='operations/test',moderation_state='Approved')))

    def preview(self):
        return self.review.review(self.vid,{'sourcePath':str(self.new)})

    def approve(self,p):
        return self.review.commit(self.vid,{**p,'approveReplacement':True},lambda:self.creds)

    def replace(self):
        p=self.preview();self.assertTrue(p['valid'],p['blockers'])
        with self.cloud(222)[0] as upload,self.cloud(222)[1]:
            v=self.approve(p);upload.assert_called_once()
        return v

    def test_compare_replace_rollback_and_forward(self):
        p=self.preview();self.assertTrue(p['valid']);self.assertNotEqual(p['oldPreview'],p['newPreview'])
        self.assertEqual(self.registry.get_variant(self.vid)['published_id'],'111')
        self.assertEqual(self.replace()['published_id'],'222')
        history=self.review.overview(self.vid)['history'];self.assertEqual(len(history),2)
        for asset in ('111','222'):
            h=next(h for h in history if h['image_asset_id']==asset)
            p=self.review.review(self.vid,{'publicationId':h['id']});self.assertTrue(p['valid'])
            with mock.patch('services.texture_atlas_registry.create_image_asset') as cloud:
                result=self.review.commit(self.vid,{**p,'approveReplacement':True},mock.Mock(side_effect=AssertionError('credentials not required')))
                self.assertEqual(result['published_id'],asset);cloud.assert_not_called()
            self.assertEqual(self.registry.binding('location_asset','prop')['published_id'],asset)
        self.assertEqual(self.registry.binding('real_estate','house:house')['revision'],4)
        self.assertEqual(len(self.review.overview(self.vid)['history']),4)

    def test_wrong_dimensions_block_before_mutation(self):
        Image.new('RGB',(32,64),'blue').save(self.new)
        p=self.preview();self.assertFalse(p['valid']);self.assertIn('Dimensions changed',' '.join(p['blockers']))
        with mock.patch('services.texture_atlas_registry.create_image_asset') as upload:
            with self.assertRaises(ValueError):self.approve(p)
            upload.assert_not_called()
        self.assertFalse(self.registry.get_variant(self.vid)['replacementPending'])

    def test_stale_review_and_unapproved(self):
        p=self.preview()
        with self.assertRaisesRegex(ValueError,'approval'):self.review.commit(self.vid,p,lambda:self.creds)
        self.registry.bind('weapon','newconsumer',self.vid)
        with self.assertRaisesRegex(ValueError,'review changed'):self.approve(p)
        p=self.preview();Image.new('RGB',(64,64),'green').save(self.new)
        with self.assertRaisesRegex(ValueError,'review changed'):self.approve(p)

    def test_mesh_override_and_pinned_lod(self):
        fbx=self.root/'test.fbx';fbx.write_bytes(b'FBX test')
        self.loc.register({'slug':'mesh','nameEn':'Mesh','category':'decoration','modelSourcePath':str(fbx),'atlasVariantId':self.vid})
        with self.registry.connect() as db:
            db.execute("UPDATE location_assets SET mesh_options_json=? WHERE slug='mesh'",('{"roof":{"atlasVariantId":'+str(self.vid)+'}}',))
            db.execute('CREATE TABLE mnpc_lod1(kind TEXT,slug TEXT,revision INTEGER,atlas_variant_id INTEGER)')
            db.execute('INSERT INTO mnpc_lod1 VALUES(?,?,?,?)',('monster','test',1,self.vid))
        p=self.preview();self.assertFalse(p['valid']);self.assertIn('mesh:roof',[r['consumer_id'] for r in p['consumers']]);self.assertIn('monster:test',[r['consumer_id'] for r in p['consumers']])

    def test_missing_history_source_blocks_restore(self):
        self.replace();old=next(r for r in self.review.overview(self.vid)['history'] if r['image_asset_id']=='111')
        v=self.registry.get_variant(self.vid)
        while path:=self.review._source(v,old['sha256']):path.unlink()
        self.assertFalse(next(r for r in self.review.overview(self.vid)['history'] if r['id']==old['id'])['available'])
        with self.assertRaisesRegex(ValueError,'unavailable'):self.review.review(self.vid,{'publicationId':old['id']})

    def test_pending_upload_blocks_review(self):
        p=self.preview()
        with mock.patch('services.texture_atlas_registry.create_image_asset',side_effect=TimeoutError('ambiguous')):
            with self.assertRaises(TimeoutError):self.approve(p)
        self.assertFalse(self.preview()['valid'])
        self.assertEqual(self.registry.get_variant(self.vid)['published_id'],'111')

    def test_initial_imported_publication_is_preserved(self):
        with self.registry.connect() as db:db.execute('DELETE FROM texture_atlas_publications WHERE variant_id=?',(self.vid,))
        self.replace()
        self.assertEqual({r['image_asset_id'] for r in self.review.overview(self.vid)['history']},{'111','222'})

    def test_route_exports_all_domains_and_never_automatically_syncs(self):
        deps=dict.fromkeys(('deco_layouts','locations','monster_spawns','npc_place_spawn','npc_register_spawn','npc_spawns','options_store','request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines'))
        stores={n:SimpleNamespace(export=mock.Mock()) for n in ('weapons','arrows','real_estate','monsters','npcs')}
        deps.update(stores,location_assets=self.loc,publication_credentials=lambda _:self.creds)
        url=f'/api/texture-atlases/variants/{self.vid}/revision-'
        status,p=route(url+'preview',lambda:{'sourcePath':str(self.new)},deps);self.assertEqual(status,200,p)
        with self.cloud(222)[0],self.cloud(222)[1]:
            status,result=route(url+'commit',lambda:{**p,'approveReplacement':True},deps)
        self.assertEqual(status,200,result);self.assertTrue(result['requiresExplicitStudioSync'])
        for store in stores.values():store.export.assert_called_once()

    def test_direct_id_block_and_shared_binding_resolution(self):
        with self.registry.connect() as db:
            db.execute('CREATE TABLE weapon_textures(weapon_slug TEXT, asset_id TEXT)')
            db.execute("INSERT INTO weapon_textures VALUES('legacy','111')")
        p=self.preview();self.assertFalse(p['valid']);self.assertIn('weapon:legacy', ' '.join(p['blockers']))
        self.registry.bind('weapon','legacy',self.vid)
        self.assertTrue(self.preview()['valid'])

    def test_interface_and_alias_block(self):
        self.registry.bind('interface','gameplay',self.vid)
        self.assertFalse(self.preview()['valid'])
        self.registry.unbind('interface','gameplay')
        other=self.root/'other_64x64_atlas.png';Image.new('RGB',(64,64),'red').save(other)
        self.registry.register_file(str(other))
        with self.registry.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET published_id='111',published_sha256=source_sha256 WHERE id<>?",(self.vid,))
        self.assertFalse(self.preview()['valid'])
