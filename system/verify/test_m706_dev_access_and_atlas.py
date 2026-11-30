"""M706: no secondary QA identity policy, existing Image metadata read, runtime projection."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.texture_atlas_registry import AtlasRegistry
from services.interface_icon_catalog import GAMEPLAY_ATLAS, refresh_gameplay_moderation
from services.gameplay_icon_runtime import export, runtime_image_id
from opencloud_assets import get_asset
from api.write_world import route

class M706(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        folder = self.root / 'assets/authoring/ui'
        folder.mkdir(parents=True)
        (self.root / '.control-center').mkdir()
        for name in ('hud_icon_glyphs.luau', GAMEPLAY_ATLAS+'.json'):
            shutil.copy2(ROOT / 'assets/authoring/ui' / name, folder / name)
        self.png = folder / (GAMEPLAY_ATLAS+'.png')
        Image.new('RGBA',(640,512),(255,255,255,128)).save(self.png)
        self.registry = AtlasRegistry(self.root)
        self.variant = self.registry.register_file(str(self.png))
        with self.registry.connect() as db:
            db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=?,moderation_state=? WHERE id=?',
                       ('12345',self.variant['source_sha256'],'Reviewing',self.variant['id']))
        self.metadata = {'assetId':'12345','assetType':'Image','moderationResult':{'moderationState':'Approved'}}

    def test_live_check_preserves_id_and_never_uploads(self):
        with patch('opencloud_assets.get_asset',return_value=self.metadata) as lookup, patch('services.texture_atlas_registry.create_image_asset') as create:
            data = refresh_gameplay_moderation(self.registry,api_key='fake')
            lookup.assert_called_once_with('12345',api_key='fake')
            create.assert_not_called()
        self.assertEqual(data['publication'],{'assetId':'12345','moderationState':'Approved','current':True})
        self.assertEqual(export(self.registry),'12345')
        self.assertEqual(runtime_image_id(self.root),'12345')

    def test_invalid_or_changed_cloud_identity_does_not_update(self):
        for result in ({**self.metadata,'assetId':'99'}, {**self.metadata,'assetType':'Model'}, {**self.metadata,'moderationResult':{}}):
            with patch('opencloud_assets.get_asset',return_value=result), self.assertRaises(ValueError):
                refresh_gameplay_moderation(self.registry,api_key='fake')
        self.assertEqual(self.registry.get_variant(self.variant['id'])['moderation_state'],'Reviewing')
        Image.new('RGBA',(640,512),'red').save(self.png)
        with patch('opencloud_assets.get_asset') as lookup, self.assertRaises(ValueError):
            refresh_gameplay_moderation(self.registry,api_key='fake')
        lookup.assert_not_called()

    def test_no_empty_stale_projection_in_build(self):
        export(self.registry)
        target=self.root/'src/client/HudIconArt.luau'
        code=target.read_text()
        for broken in (code.replace('rbxassetid://12345',''), code+'-- stale extra\n'):
            target.write_text(broken)
            with self.assertRaisesRegex(ValueError,'missing/stale'):
                runtime_image_id(self.root)
        self.assertIn('gameplayAtlasId',(ROOT/'system/control-center/services/location_runtime_build.py').read_text())

    def test_api_resolves_existing_id_only_and_uses_get(self):
        deps={name:None for name in ('deco_layouts','locations','monster_spawns','npc_place_spawn','npc_register_spawn','npc_spawns','options_store','request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines')}
        deps.update(location_assets=SimpleNamespace(atlases=self.registry),publication_credentials=lambda _: {'apiKey':'fake'})
        with patch('opencloud_assets._json_http',return_value=self.metadata) as http:
            self.assertEqual(route('/api/texture-atlases/gameplay-moderation',lambda:{'assetId':'99'},deps)[0],400)
            http.assert_not_called()
            status, data = route('/api/texture-atlases/gameplay-moderation',lambda:{},deps)
            self.assertEqual(status,200,data)
            req=http.call_args.args[0]
            self.assertEqual(req.get_method(),'GET')
            self.assertEqual(req.full_url,'https://apis.roblox.com/assets/v1/assets/12345')
            self.assertEqual(req.get_header('X-api-key'),'fake')
        with self.assertRaises(RuntimeError): get_asset('1/2',api_key='fake')

    def test_qa_atlas_boundary_no_new_fetch_or_scheduler(self):
        code=(ROOT/'src/client/HudIcons.luau').read_text().split('function Icons.AtlasStatus()',1)[1].split('function Icons.Has',1)[0]
        self.assertIn('GetAssetFetchStatus',code)
        self.assertNotIn('PreloadAsync',code)
        self.assertNotIn('Connect',code)
        self.assertIn('value.gameplayAtlas=Icons.AtlasStatus()', (ROOT/'src/client/dev/RuntimeAcceptanceCapture.luau').read_text())

if __name__ == '__main__': unittest.main()
