"""M800a: confirmed draft WAV replacement via existing registry and export API."""
import base64
import threading
import unittest
from unittest.mock import patch
from urllib.parse import urlparse

import test_m748_sound_timelines as fixture
from test_m747_sound_catalog import wav
from api import sounds
import opencloud_assets as cloud


class SoundReplacement(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.store=self.f.catalog
        self.deps=dict(sounds=self.store,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.item=self.f.register(approve=False)
        self.old=self.store.row(self.item['id'])
        self.payload=dict(name='heavy',event='step',variant=1,sourceFilename=self.item['filename'],wav=base64.b64encode(wav(frames=1600,value=8)).decode())
        self.confirm=dict(id=self.old['id'],sha=self.old['sha'])
    def write(self,**changes):
        return sounds.write('/api/sounds/register',lambda:dict(self.payload,**changes),self.deps)
    def test_explicit_replacement_preserves_identity_and_bindings(self):
        alias=self.f.register(name='alias',approve=False)
        self.store.save(dict(id=self.old['id'],events=['land'],profile={'volume':.25,'distance':75,'pitch':0}))
        before=self.store.row(self.old['id'])
        self.f.save(self.f.marker(variant=self.item['filename']))
        manifest=self.f.timeline.path.read_bytes()
        self.assertEqual(self.write()[0],400)
        self.assertEqual(self.store.row(self.old['id']),before)
        code,result=self.write(replace=self.confirm);self.assertEqual(code,200,result);self.assertTrue(result['replaced'])
        after=self.store.row(self.old['id']);self.assertNotEqual(after['sha'],before['sha'])
        self.assertEqual({k:v for k,v in after.items() if k!='sha'},{k:v for k,v in before.items() if k!='sha'})
        self.assertEqual(self.f.timeline.path.read_bytes(),manifest)
        self.assertEqual(self.f.runtime(),{})
        self.assertEqual(self.store.row(alias['id'])['sha'],before['sha'])
        self.assertEqual(self.store.path(before['sha']).read_bytes(),wav())
        self.assertEqual(base64.b64decode(self.store.preview(after['id'])['wav']),wav(frames=1600,value=8))
        code,snap=sounds.read(urlparse('/api/sounds'),self.deps);self.assertEqual(code,200)
        row=next(r for r in snap['items'] if r['id']==after['id']);self.assertEqual(row['duration'],.2);self.assertTrue(row['replaceable'])
        with patch.object(cloud,'create_audio_asset',return_value='operations/new') as create:
            self.store.publish(after['id'],dict(self.f.config,apiKey='test'),'publish')
            self.assertEqual(create.call_args.args[0],self.store.path(after['sha']))
    def test_invalid_stale_and_identical(self):
        for overrides in (dict(replace={}),dict(replace=dict(self.confirm,id=999)),dict(replace=dict(self.confirm,sha='a'*64)),dict(replace=self.confirm,variant=2),dict(replace=self.confirm,variant=''),dict(replace=self.confirm,wav='bad')):
            self.assertEqual(self.write(**overrides)[0],400,overrides)
            self.assertEqual(self.store.row(self.old['id']),self.old)
        status,result=self.write(replace=self.confirm,wav=base64.b64encode(wav()).decode());self.assertEqual(status,200);self.assertTrue(result['existing'])
        self.assertEqual(self.write(replace=self.confirm)[0],200)
        self.assertEqual(self.write(replace=self.confirm)[0],400)
    def test_publication_history_any_creator_and_alias(self):
        for state in ('submitting','pending','published','uncertain'):
            self.store._set(self.old['sha'],'group:99',state=state)
            row=self.store.snapshot(self.f.config)['items'][0]
            self.assertEqual(row['state'],'registered');self.assertFalse(row['replaceable'])
            self.assertEqual(self.write(replace=self.confirm)[0],400)
            self.assertEqual(self.store.row(self.old['id']),self.old)
    def test_publication_and_replacement_are_serialized(self):
        entered=threading.Event();release=threading.Event();done=threading.Event();results=[];errors=[]
        def upload(*args,**kwargs):
            entered.set()
            if not release.wait(5):raise RuntimeError('test timeout')
            return 'operations/new'
        def publish():
            try:self.store.publish(self.old['id'],dict(self.f.config,apiKey='test'),'publish')
            except Exception as exc:errors.append(exc)
        def replace():
            try:results.append(self.write(replace=self.confirm))
            except Exception as exc:errors.append(exc)
            finally:done.set()
        with patch.object(cloud,'create_audio_asset',side_effect=upload):
            a=threading.Thread(target=publish);b=threading.Thread(target=replace)
            a.start()
            try:
                self.assertTrue(entered.wait(5));b.start();self.assertFalse(done.wait(.05))
            finally:
                release.set();a.join(5)
                if b.ident is not None:b.join(5)
        self.assertFalse(errors);self.assertTrue(done.is_set());self.assertEqual(results[0][0],400)
        self.assertEqual(self.store.row(self.old['id']),self.old)
