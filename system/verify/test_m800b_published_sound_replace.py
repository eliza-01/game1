"""M800b: published WAV replacement keeps the last approved creator-specific audio live."""
import base64
import json
import unittest
from unittest.mock import patch

import test_m748_sound_timelines as fixture
from test_m747_sound_catalog import wav
from api import sounds
from services.sound_catalog import SoundCatalog
from services.sound_environment import SoundEnvironment, RUNTIME
import opencloud_assets as cloud


class PublishedReplacement(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.store=self.f.catalog
        self.deps=dict(sounds=self.store,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config,
                       publication_credentials=lambda:dict(self.f.config,apiKey='test'))
        self.item=self.f.register()
        self.old=self.store.row(self.item['id'])
        self.env=SoundEnvironment(self.f.root,self.store,lambda:self.f.config)
        self.f.save(self.f.marker(variant=self.item['filename']))
        self.env.save(dict(mode='materials',profile={'terrain':{'grass':':heavy:step'}},revision=self.env.snapshot()['revision']))
        self.timeline=self.f.timeline.path.read_bytes()
        self.environment=self.env.load()
    def replace(self,value=7,frames=1600,expected=None):
        r=expected or self.store.row(self.old['id'])
        return sounds.write('/api/sounds/register',lambda:dict(name=r['name'],owner=r['owner'],event=r['event'],variant=r['variant'],sourceFilename=r['filename'],replace={'id':r['id'],'sha':r['sha']},wav=base64.b64encode(wav(frames=frames,value=value)).decode()),self.deps)
    def publish(self,action):
        code,result=sounds.write('/api/sounds/'+action,lambda:dict(id=self.old['id']),self.deps)
        self.assertEqual(code,200,result);return result
    def assert_runtime(self,asset,duration):
        v=self.f.runtime()['guardian_01']['clips']['100']['markers'][0]['variants'][0]
        rt=json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
        surface=rt['cues'][rt['materials']['terrain']['grass']]['variants'][0]
        for variant in (v,surface):
            self.assertEqual(variant['assetId'],asset);self.assertEqual(variant['duration'],duration)
        self.assertEqual(self.f.timeline.path.read_bytes(),self.timeline);self.assertEqual(self.env.load(),self.environment)
    def test_published_replacement_full_transition_and_alias(self):
        alias=self.f.register(name='alias')
        self.assertTrue(self.store.snapshot(self.f.config)['items'][0]['replaceable'])
        code,result=self.replace();self.assertEqual(code,200,result);self.assertTrue(result['replaced'])
        r=self.store.row(self.old['id']);self.assertNotEqual(r['sha'],self.old['sha'])
        self.assertEqual({k:v for k,v in r.items() if k!='sha'},{k:v for k,v in self.old.items() if k!='sha'})
        self.assertEqual(self.store.row(alias['id'])['sha'],self.old['sha'])
        self.assertEqual(self.store.path(self.old['sha']).read_bytes(),wav())
        row=next(x for x in self.store.snapshot(self.f.config)['items'] if x['id']==r['id'])
        self.assertEqual(row['state'],'registered');self.assertEqual(row['previousApproved']['asset_id'],'900')
        self.assertEqual(row['duration'],.2);self.assert_runtime('900',.1)
        with patch.object(cloud,'create_audio_asset',return_value='operations/new') as create:
            self.assertEqual(self.publish('publish')['state'],'pending');self.assertEqual(create.call_args.args[0],self.store.path(r['sha']))
        self.assertEqual(self.replace(value=8)[0],400);self.assert_runtime('900',.1)
        with patch.object(cloud,'get_operation',return_value={'done':True,'response':{'assetId':'999','moderationResult':{'moderationState':'Reviewing'}}}):
            self.assertFalse(self.publish('refresh')['replaceable'])
        self.assert_runtime('900',.1)
        with patch.object(cloud,'get_asset',return_value={'moderationResult':{'moderationState':'Approved'}}):
            self.assertTrue(self.publish('refresh')['replaceable'])
        self.assert_runtime('999',.2)
        self.assertEqual(self.replace(value=8)[0],200);self.assert_runtime('999',.2)
        reopened=SoundCatalog(self.f.root,self.f.anim)
        self.assertEqual(next(x for x in reopened.snapshot(self.f.config)['items'] if x['id']==r['id'])['previousApproved']['asset_id'],'999')
    def test_creator_specific_fallback_draft_replacement_and_stale_cas(self):
        self.store._set(self.old['sha'],'user:20',state='published',asset_id='2000',moderation='Approved')
        self.assertEqual(self.replace()[0],200);self.assertEqual(self.replace(value=8)[0],200)
        self.assertEqual(self.replace(value=9,expected=self.old)[0],400)
        self.assert_runtime('900',.1)
        self.f.config['creatorId']='20';self.f.timeline.export();self.env.export();self.assert_runtime('2000',.1)
        self.f.config['creatorId']='30';self.f.timeline.export();self.env.export();self.assertEqual(self.f.runtime(),{})
        self.assertFalse(any('previousApproved' in x for x in self.store.snapshot(self.f.config)['items']))
    def test_failed_or_uncertain_new_upload_keeps_old_runtime(self):
        self.assertEqual(self.replace()[0],200)
        with patch.object(cloud,'create_audio_asset',side_effect=TimeoutError('uncertain')):
            self.assertEqual(self.publish('publish')['state'],'uncertain')
        self.assert_runtime('900',.1);self.assertEqual(self.replace(value=8)[0],400)

    def test_definitive_failure_or_rejection_can_be_replaced(self):
        self.assertEqual(self.replace()[0],200)
        with patch.object(cloud,'create_audio_asset',return_value='operations/new'):
            self.publish('publish')
        with patch.object(cloud,'get_operation',return_value={'done':True,'error':{'message':'rejected'}}):
            self.assertTrue(self.publish('refresh')['replaceable'])
        self.assert_runtime('900',.1)
        self.assertEqual(self.replace(value=8)[0],200)
        sha=self.store.row(self.old['id'])['sha']
        self.store._set(sha,'user:10',state='published',asset_id='999',moderation='Rejected')
        self.assertEqual(self.replace(value=9)[0],200)
        self.assert_runtime('900',.1)
