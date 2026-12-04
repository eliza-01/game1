"""M750 identity, reassignment, dependency protection; cloud calls mocked."""
import base64
import json
from unittest.mock import patch
import test_m748_sound_timelines as fixture
from test_m747_sound_catalog import wav
from api import sounds
import opencloud_assets as cloud

# Reuse the real catalog / timeline fixture, but do not discover inherited tests twice.
import unittest
class SoundWorkflow(unittest.TestCase):
    def setUp(self):
        self.fixture=fixture.SoundTimelineTest();self.fixture.setUp();self.addCleanup(self.fixture.doCleanups)
        self.store=self.fixture.catalog;self.timeline=self.fixture.timeline;self.config=self.fixture.config
        self.config['apiKey']='test'; self.deps={'sounds':self.store,'sound_timelines':self.timeline,'publication_config':lambda:self.config,'publication_credentials':lambda:self.config}
    def request(self,action,**payload):return sounds.write('/api/sounds/'+action,lambda:payload,self.deps)
    def create(self,**kwargs):
        return self.store.register(dict(wav=base64.b64encode(wav()).decode(),event='death',**kwargs))
    def test_owner_identity_and_event_only(self):
        with self.assertRaisesRegex(ValueError,'belongs to guardian_02'):
            self.create(owner='guardian_01',name='roar',sourceFilename='guardian_02_roar_death_01.wav')
        with self.assertRaisesRegex(ValueError,'Unregistered monster identity'):
            self.create(owner='guardian_01',name='roar',sourceFilename='guardian_01_02_roar_death_01.wav')
        a=self.create(owner='guardian_01',name='',sourceFilename='guardian_01_death_01.wav')
        self.assertEqual(a['filename'],'guardian_01_death_01.wav')
        self.assertEqual(self.store.row(a['id'])['name'],'')
        self.assertEqual(self.create(owner='',name='guardian_02',sourceFilename='guardian_02_death_01.wav')['filename'],'guardian_02_death_01.wav')
    def test_source_folder_alias_and_wrong_owner(self):
        class Animations:
            def snapshot(self):return {'monsters':[{'slug':'wooden_guardian','name_en':'Wooden Guardian'},{'slug':'gremlin','name_en':'Gremlin'}]}
            def list_for_monster(self,slug):return [{'clip_id':slug+'_death'}]
        # The real dump uses slug wooden_guardian and registered source folder wooden_guardian_01.
        original=self.store.animations;self.store.animations=Animations();self.addCleanup(setattr,self.store,'animations',original)
        path=self.store.root/'assets/manifests/monster-animations.json';path.parent.mkdir(parents=True,exist_ok=True)
        path.write_text(json.dumps({'profiles':[{'monster_slug':'wooden_guardian','scan_root':r'E:\Blender\wooden_guardian_01\animations'}]}),encoding='utf-8')
        self.assertEqual(self.store.monsters()[0]['filePrefix'],'wooden_guardian_01')
        a=self.create(owner='wooden_guardian',name='',sourceFilename='wooden_guardian_01_death_01.wav')
        self.assertEqual(a['filename'],'wooden_guardian_01_death_01.wav')
        with self.assertRaisesRegex(ValueError,'Unregistered monster identity'):
            self.create(owner='wooden_guardian',name='',sourceFilename='wooden_guardian_02_death_01.wav')
    def test_reassign_preserves_pending_and_approved_publication(self):
        a=self.create(owner='guardian_01',name='roar')['id'];before=self.store.row(a)
        with patch.object(cloud,'create_audio_asset',return_value='operations/1') as create:
            self.assertEqual(self.request('publish',id=a)[1]['state'],'pending')
            status,out=self.request('reassign',id=a,owner='guardian_02',name='roar',variant=1)
            self.assertEqual(status,200);self.assertEqual(out['filename'],'guardian_02_roar_death_01.wav')
            self.assertEqual(self.store.row(a)['sha'],before['sha']);self.assertEqual(self.store.row(a)['profile'],before['profile'])
            self.assertEqual(self.request('publish',id=a)[1]['operation'],'operations/1');create.assert_called_once()
        with patch.object(cloud,'get_operation',return_value={'done':True,'response':{'assetId':'42','moderationResult':{'moderationState':'Reviewing'}}}):
            self.assertEqual(self.request('refresh',id=a)[1]['asset_id'],'42')
        with patch.object(cloud,'get_asset',return_value={'moderationResult':{'moderationState':'Approved'}}):
            self.assertEqual(self.request('refresh',id=a)[1]['moderation'],'Approved')
        self.assertEqual(self.request('reassign',id=a,owner='',name='roar',variant=1)[0],200)
        self.assertEqual(self.store.snapshot(self.config)['items'][0]['asset_id'],'42')
        self.assertEqual(len(list(self.store.content.glob('*.wav'))),1)
    def test_reassign_blocks_bound_variant_or_group(self):
        f=self.fixture;a=f.register(owner=f.owner)['id'];f.save(f.marker(group=f.owner+':heavy:step'))
        before=self.timeline.path.read_bytes();self.assertEqual(self.request('reassign',id=a,owner='guardian_02',name='heavy')[0],400)
        self.assertEqual(self.timeline.path.read_bytes(),before);self.assertEqual(self.store.row(a)['owner'],f.owner)
        f.save();self.assertEqual(self.request('reassign',id=a,owner='guardian_02',name='heavy')[0],200)
    def test_reassign_collision_and_old_wrong_prefix(self):
        a=self.create(owner='guardian_01',name='roar')['id'];b=self.create(owner='guardian_02',name='roar')['id']
        self.assertEqual(self.request('reassign',id=a,owner='guardian_02',name='roar')[0],400)
        self.assertEqual(self.request('reassign',id=a,owner='guardian_02',name='roar',variant=2)[0],200)
        # Simulate a pre-M750 erroneous registration; don't rely on importing invalid names now.
        from sqlite_connection import connect
        with connect(self.store.db) as c:c.execute('UPDATE sound_variants SET name=?,filename=? WHERE id=?',('guardian_01','guardian_02_guardian_01_death_01.wav',b))
        status,out=self.request('reassign',id=b,owner='guardian_01',name='guardian_01',variant=1)
        self.assertEqual(status,200);self.assertEqual(out['filename'],'guardian_01_death_01.wav')
