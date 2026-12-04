import base64
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urlparse
import wave

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.sound_catalog import SoundCatalog, inspect_wav
from api import sounds
import opencloud_assets as cloud


def wav(channels=1,frames=800,value=0):
    out=io.BytesIO()
    with wave.open(out,'wb') as w:
        w.setnchannels(channels); w.setsampwidth(2); w.setframerate(8000)
        w.writeframes(bytes([value,0])*frames*channels)
    return out.getvalue()


class Animations:
    def snapshot(self): return {'monsters':[{'slug':'wooden_guardian_01','name_en':'Guardian'},{'slug':'empty','name_en':'Empty'}]}
    def list_for_monster(self,slug): return [{'clip_id':'x'}] if slug=='wooden_guardian_01' else []


class Sounds(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.store=SoundCatalog(Path(self.tmp.name),Animations())
        self.config={'configured':True,'creatorType':'user','creatorId':'123','apiKey':'secret'}
    def register(self,**kwargs):
        return self.store.register(dict(name='heavy',event='fall',wav=base64.b64encode(wav()).decode(),**kwargs))
    def rows(self): return self.store.snapshot(self.config)['items']
    def test_identity_and_variants(self):
        a=self.register();b=self.register();c=self.register(owner='wooden_guardian_01')
        self.assertEqual([a['filename'],b['filename'],c['filename']],['heavy_fall_01.wav','heavy_fall_02.wav','wooden_guardian_01_heavy_fall_01.wav'])
        self.assertEqual(len(list(self.store.content.glob('*.wav'))),1)
        self.assertEqual(len({r['group'] for r in self.rows()}),2)
        self.assertEqual([r['slug'] for r in self.store.monsters()],['wooden_guardian_01'])
        with self.assertRaises(ValueError): self.register(owner='empty')
    def test_validation(self):
        for raw in (b'not wav',wav(2),wav()[:-2]):
            with self.assertRaises(ValueError): inspect_wav(raw)
        with self.assertRaises(ValueError): self.store.register({'name':'../bad','event':'fall'})
        with self.assertRaises(ValueError): self.register(variant=0)
        with self.assertRaises(ValueError): self.register(events=['fake'])
    def test_duplicate_and_settings(self):
        a=self.register(variant=1);b=self.register(variant=1)
        self.assertEqual(a['id'],b['id']);self.assertTrue(b['existing'])
        self.store.save({'id':a['id'],'events':['death'],'profile':{'volume':.2}})
        self.assertEqual(self.rows()[0]['events'],['death','fall']);self.assertEqual(self.rows()[0]['profile']['volume'],.2)
        self.assertEqual(base64.b64decode(self.store.preview(a['id'])['wav']),wav())
        with self.assertRaises(ValueError): self.store.save({'id':a['id'],'profile':{'volume':'nan'}})
    def test_publish_reuse_and_resume(self):
        a=self.register()['id'];b=self.register(owner='wooden_guardian_01')['id']
        with patch.object(cloud,'create_audio_asset',return_value='operations/abc') as create:
            self.assertEqual(self.store.publish(a,self.config,'publish')['state'],'pending')
            self.assertEqual(self.store.publish(b,self.config,'publish')['operation'],'operations/abc');create.assert_called_once()
        self.store=SoundCatalog(Path(self.tmp.name),Animations())
        with patch.object(cloud,'get_operation',return_value={'done':True,'response':{'assetId':'42','moderationResult':{'moderationState':'Reviewing'}}}):
            self.assertEqual(self.store.publish(b,self.config,'refresh')['asset_id'],'42')
        with patch.object(cloud,'get_asset',return_value={'moderationResult':{'moderationState':'Approved'}}):
            self.store.publish(a,self.config,'refresh')
        self.assertEqual({r['asset_id'] for r in self.rows()},{'42'});self.assertEqual({r['moderation'] for r in self.rows()},{'Approved'})
        self.assertEqual(self.store.snapshot(dict(self.config,creatorId='456'))['items'][0]['state'],'registered')
        self.assertNotIn('secret',str(self.store.snapshot(self.config)))
    def test_uncertain_never_resubmits(self):
        a=self.register()['id']
        with patch.object(cloud,'create_audio_asset',side_effect=TimeoutError('timeout')) as create:
            self.assertEqual(self.store.publish(a,self.config,'publish')['state'],'uncertain')
            self.store.publish(a,self.config,'publish');create.assert_called_once()
        with self.assertRaises(ValueError):self.store.publish(a,self.config,'refresh')
    def test_routes_and_transport(self):
        deps={'sounds':self.store,'publication_config':lambda:self.config,'publication_credentials':lambda:self.config}
        self.assertEqual(sounds.read(urlparse('/api/sounds'),deps)[0],200)
        self.assertEqual(sounds.write('/api/sounds/register',lambda:{},deps)[0],400)
        self.assertIsNone(sounds.read(urlparse('/api/monsters'),deps))
        a=self.register()['id']
        with patch.object(cloud,'_json_http',return_value={'path':'operations/1'}) as http:
            self.store.publish(a,self.config,'publish')
            req=http.call_args.args[0];self.assertIn(b'"assetType":"Audio"',req.data);self.assertIn(b'audio/wav',req.data)
        self.assertEqual(sounds.read(urlparse('/api/sounds/preview?id='+str(a)),deps)[0],200)
        # Composition root must supply both sides.
        text=(ROOT/'system/control-center/host_agent.py').read_text()
        self.assertEqual(text.count('"sounds": sounds'),2)


if __name__=='__main__': unittest.main()
