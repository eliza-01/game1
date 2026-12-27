"""Central inventory, exact target/selection, shared receipts and snapshot references."""
import json
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import unittest
import test_m748_sound_timelines as fixture
from services import experience_access as access
from api import experience_access as api
import opencloud_assets as cloud


class ExperienceAccessTest(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.f.register()
        self.root=Path(self.f.root)
        self.deps=dict(sounds=self.f.catalog,publication_config=lambda:self.f.config,
            publication_credentials=lambda:dict(self.f.config,apiKey='test-secret'),
            location_assets=SimpleNamespace(atlases=SimpleNamespace(catalog=lambda:[{'atlasKey':'test','variants':[{'published_id':'1234','resolution':'128x128'},{'published_id':'5678','retired':True,'resolution':'64x64'}]}])))
        p=self.root/'assets/manifests/armor-equipment.json';p.parent.mkdir(parents=True,exist_ok=True)
        p.write_text(json.dumps({'items':[{'asset_id':'2000','atlas_image_id':'1234','creatorId':'99999','itemId':'42'}]}))
        p=self.root/'src/client/Example.luau';p.parent.mkdir(parents=True,exist_ok=True);p.write_text('local x="rbxassetid://1234"')
        p=self.root/'.control-center/runtime-builds/runtime_1/runtime_place.rbxlx';p.parent.mkdir(parents=True,exist_ok=True)
        p.write_text('<roblox><Item class="MeshPart"><Properties><Content name="MeshId"><url>rbxassetid://3333</url></Content><Content name="TextureID"><url>rbxassetid://1234</url></Content></Properties></Item></roblox>')
    def test_inventory(self):
        result=access.snapshot(self.deps);entries={r['assetId']:r for r in result['entries']}
        self.assertIn('1234',entries);self.assertEqual(entries['1234']['categories'],['Images / atlases']);self.assertIn('3333',entries);self.assertIn('2000',entries);self.assertIn('900',entries)
        self.assertNotIn('99999',entries);self.assertNotIn('5678',entries);self.assertNotIn('42',entries)
        self.assertEqual(result['runtimeSnapshot'],'runtime_1')
    def test_grants_share_receipts_and_refuse_unknown_or_stale_target(self):
        self.f.catalog.permissions.save({'universe':'7','automatic':True})
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[900,1234]}) as request:
            result=access.grant(self.deps,{'universe':'7','assetIds':['1234','900','900']})
            self.assertEqual(request.call_args.args,('7',['900','1234']))
            self.assertEqual(result['confirmed'],2)
            self.assertEqual(self.f.catalog.permissions.snapshot(self.f.catalog.snapshot(self.f.config)['items'])['confirmed'],1)
            for data in ({'universe':'7','assetIds':['99999']},{'universe':'8','assetIds':['3333']}):
                self.assertEqual(api.write('/api/experience-access/grant',lambda:data,self.deps)[0],400)
            self.assertEqual(request.call_count,1)
