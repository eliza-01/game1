from diagnostic_payloads import require_payloads
import base64
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import urlsplit
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api.read_world import route as read
from api.write_world import route as write
from services.interface_icon_catalog import GAMEPLAY_ATLAS, gameplay_catalog
from services.texture_atlas_registry import AtlasRegistry, parse_filename
from opencloud_assets import UploadResult
from PIL import Image


class GameplayAtlasM671(unittest.TestCase):
    def setUp(self):
        require_payloads(self, ROOT, ["assets/authoring/ui/interface_gameplay_01_640x512_atlas.png"])
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        (root / '.control-center').mkdir()
        self.folder = root / 'assets/authoring/ui'
        shutil.copytree(ROOT / 'assets/authoring/ui', self.folder)
        self.registry = AtlasRegistry(root)
        self.sources = {'location_assets': SimpleNamespace(atlases=self.registry, export=lambda: None)}
        self.deps = {name: None for name in ('deco_layouts','locations','monster_spawns',
            'npc_place_spawn','npc_register_spawn','npc_spawns','options_store',
            'request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines')}
        self.deps.update(self.sources, real_estate=SimpleNamespace(export=lambda:None),
                         publication_credentials=lambda _: {'apiKey':'fake','creatorType':'User','creatorId':'1'})

    def get(self):
        status, result = read(urlsplit('/api/interface-icons/gameplay'), self.sources, None)
        self.assertEqual(status, 200, result)
        return result

    def publish(self, data):
        plan = data['review']
        return write('/api/texture-atlases/publish-reviewed', lambda: {
            'sourcePath':plan['sourcePath'],'sha256':plan['sha256'],
            'expectedVariantId':(plan['existing'] or {}).get('id',0),
            'expectedPublishedId':(plan['existing'] or {}).get('publishedId',''),
            'approveReplacement':False}, self.deps)

    def test_read_and_publish_roundtrip(self):
        data = self.get()
        self.assertEqual(self.registry.catalog(), [])
        self.assertEqual(parse_filename(data['review']['filename'])['version'], '01')
        self.assertEqual(base64.b64decode(data['preview'].split(',')[1]), (self.folder/(GAMEPLAY_ATLAS+'.png')).read_bytes())
        self.assertEqual(len(data['atlas']['sprites']),20)
        self.assertIsNone(data['publication'])
        with patch('services.texture_atlas_registry.create_image_asset', return_value='operations/example') as create, patch('services.texture_atlas_registry.wait_for_operation', return_value=UploadResult('operations/example','12345','1','Approved')):
            status, result = self.publish(data)
            self.assertEqual(status, 200, result)
            self.assertEqual(result['publishedAssetId'], '12345')
            self.assertEqual(result['exportWarnings'], [])
            self.assertIn('rbxassetid://12345', (self.registry.root/'src/shared/interface/GameplayIconRegistry.luau').read_text())
            self.assertEqual(self.registry.binding('interface','gameplay')['published_id'], '12345')
            self.assertEqual(create.call_args.args[0].name, GAMEPLAY_ATLAS+'.png')
            self.assertEqual(create.call_args.kwargs['display_name'], 'interface_gameplay_01 atlas 640x512')
            self.assertEqual(self.get()['publication'], {'assetId':'12345','moderationState':'Approved','current':True})
            self.assertEqual(self.publish(self.get())[0],200)
            create.assert_called_once()
        self.assertEqual(len(self.registry.catalog()),1)

    def test_conflict_does_not_silently_replace_published_atlas(self):
        original = self.folder/(GAMEPLAY_ATLAS+'.png')
        variant = self.registry.register_file(str(original))
        with self.registry.connect() as db:
            db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=? WHERE id=?',('12345',variant['source_sha256'],variant['id']))
        Image.new('RGBA',(640,512),'red').save(original)
        data=self.get()
        self.assertTrue(data['conflict'])
        self.assertFalse(data['publication']['current'])
        with patch('services.texture_atlas_registry.create_image_asset') as create:
            self.assertEqual(self.publish(data)[0],400)
            create.assert_not_called()
        self.assertEqual(self.registry.get_variant(variant['id'])['published_id'],'12345')

    def test_invalid_map_fails_closed(self):
        import json
        path=self.folder/(GAMEPLAY_ATLAS+'.json')
        data=json.loads(path.read_text())
        data['sprites']['badge.run']['offset']=[999,0]
        path.write_text(json.dumps(data))
        self.assertEqual(read(urlsplit('/api/interface-icons/gameplay'),self.sources,None)[0],400)

    def test_ui_uses_existing_publication(self):
        base=ROOT/'system/control-center/static'
        html=(base/'index.html').read_text()
        js=(base/'interface-icons.js').read_text()
        for name in ('gameplay','monsters','buffs'):
            self.assertIn(f'id="interface-nav-{name}"',html)
            self.assertIn(f'id="interface-{name}-panel"',html)
        self.assertIn('/api/texture-atlases/publish-reviewed',js)
        self.assertIn('approveReplacement:false',js)
        self.assertIn('gameplayData.conflict',js)
