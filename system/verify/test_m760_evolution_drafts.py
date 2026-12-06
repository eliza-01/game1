"""M760 authoring foundation: no generated runtime entries until v4 is verified."""
from copy import deepcopy
from pathlib import Path
import sys
import tempfile
import unittest
from urllib.parse import urlparse
from unittest.mock import patch, Mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from monster_store import MonsterStore
from services import monster_evolution as evolution
from api import read_catalog, write_actors, delete_entities


class EvolutionDrafts(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.store = MonsterStore(self.root)
        fbx = self.root/'source.fbx'; fbx.write_bytes(b'fbx')
        png = self.root/'body.png'; png.write_bytes(b'png')
        with patch('monster_store.analyze_character_fbx', return_value={'meshes':[{'name':'body'}]}):
            self.store.register({'nameEn':'Guardian','modelSourcePath':str(fbx),'texturePaths':[str(png)]})
        with self.store.connect() as db:
            db.execute("UPDATE monsters SET model_asset_id='123',model_published_sha256=model_sha256")
            db.execute("UPDATE monster_textures SET asset_id='456',published_sha256=sha256")
        self.store.export()
        self.payload = {'baseMonsterId':'guardian','tier':'rare','expectedRevision':0,
                        'baseRevision':self.store.get('guardian')['revision'],
                        'appearance':{'schemaVersion':1,'processorVersion':'tint-lab-v4',
                        'atlases':{'body':{'source':evolution.catalog(self.store)['bases'][0]['sources']['body'],
                                            'parameters':{'hueShift':180,'saturation':1.3,'invert':False}}}}}

    def test_roundtrip_is_draft_only_and_inherits_live_base(self):
        original = self.store.get('guardian')
        registry = self.root/'src/shared/monster/MonsterRegistry.luau'
        before = registry.read_bytes()
        saved = evolution.save(self.store, self.payload)
        self.assertEqual(saved['variantId'], 'guardian_rare')
        self.assertEqual(saved['base'], original)
        self.assertEqual(saved['status'], 'DRAFT')
        self.assertFalse(saved['runtimeReady'])
        self.assertEqual(registry.read_bytes(), before)
        self.assertEqual(self.store.list(), [original])
        self.assertIsNone(self.store.get('guardian_rare'))
        self.assertEqual(evolution.catalog(MonsterStore(self.root))['items'][0], saved)
        self.store.register({'slug':'guardian','stats':{'MaxHP':800}})
        current = evolution.catalog(self.store)['items'][0]
        self.assertEqual(current['base']['stats']['MaxHP'], 800)
        self.assertEqual(current['status'], 'DRAFT')
        self.assertEqual(current['appearance'], saved['appearance'])

    def test_revision_and_invalidation(self):
        saved = evolution.save(self.store, self.payload)
        with self.assertRaisesRegex(ValueError, 'stale variant'):
            evolution.save(self.store, self.payload)
        self.payload['expectedRevision'] = saved['revision']
        self.assertEqual(evolution.save(self.store, self.payload), saved)
        self.payload['appearance']['atlases']['body']['parameters']['hueShift'] = 250
        self.assertEqual(evolution.save(self.store, self.payload)['revision'], 2)
        with self.store.connect() as db:
            db.execute("UPDATE monster_textures SET asset_id='999',revision=revision+1")
        self.assertEqual(evolution.catalog(self.store)['items'][0]['status'], 'REVIEW')
        self.payload['expectedRevision'] = 2
        with self.assertRaisesRegex(ValueError, 'source atlas changed'):
            evolution.save(self.store, self.payload)

    def test_invalid_input_and_gameplay_overrides_rejected(self):
        for change in ({'tier':'normal'}, {'baseRevision':0}, {'stats':{'MaxHP':999}}, {'baseMonsterId':'guardian_rare'}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                evolution.save(self.store, {**self.payload, **change})
        for value in (float('nan'), float('inf'), {}, 'bad', 1e20):
            payload = deepcopy(self.payload)
            payload['appearance']['atlases']['body']['parameters']['hueShift'] = value
            with self.subTest(value=value), self.assertRaises(ValueError):
                evolution.save(self.store, payload)
        self.assertEqual(evolution.catalog(self.store)['items'], [])

    def test_base_and_slug_protected_until_draft_removed(self):
        evolution.save(self.store, self.payload)
        with self.assertRaisesRegex(ValueError, 'remove evolution drafts'):
            self.store.delete('guardian')
        with self.assertRaisesRegex(ValueError, 'slug reserved'):
            self.store.register({'slug':'guardian_rare','nameEn':'Other'})
        with self.assertRaises(ValueError):
            evolution.remove(self.store, {'variantId':'guardian_rare','expectedRevision':0})
        evolution.remove(self.store, {'variantId':'guardian_rare','expectedRevision':1})
        self.store.delete('guardian')
        self.assertEqual(self.store.list(), [])

    def test_delete_api_preserves_animation_profile_for_dependent_base(self):
        evolution.save(self.store, self.payload)
        dependencies = {key:Mock() for key in ('animations','location_assets','monster_animations','monster_spawns',
                        'npc_animations','npc_equipment','npc_spawns','npcs','store','weapons')}
        dependencies['monsters'] = self.store
        dependencies['monster_spawns'].monster_usage.return_value = []
        for slug in ('guardian','guardian_rare'):
            status, result = delete_entities.route('/api/monsters/'+slug, lambda:{}, dependencies)
            self.assertEqual(status, 400)
            self.assertIn('draft', result['error'])
        dependencies['monster_animations'].delete_profile.assert_not_called()
        self.assertIsNotNone(self.store.get('guardian'))

    def test_api_roundtrip_without_publish_or_sync(self):
        deps = {'monsters':self.store}
        path = '/api/monster-evolution'
        with patch('monster_store.create_model_asset') as model, patch('monster_store.create_image_asset') as image:
            status, row = write_actors.route(path, lambda: self.payload, deps)
            self.assertEqual(status, 200)
            self.assertEqual(read_catalog.route(urlparse(path), deps, lambda: {})[1]['items'], [row])
            self.assertEqual(write_actors.route(path, lambda: self.payload, deps)[0], 400)
            self.assertEqual(write_actors.route(path+'/remove', lambda: {'variantId':row['variantId'],'expectedRevision':1}, deps)[0], 200)
            model.assert_not_called(); image.assert_not_called()

    def test_hud_contract_normal_and_pool_reset(self):
        view = (ROOT/'src/client/combat/HealthBarView.luau').read_text()
        self.assertIn('Rarity.StarColor(model:GetAttribute("MonsterRarity"))', view)
        self.assertIn('star.TextColor3 = rarityColor or Rarity.NormalColor', view)
        self.assertIn('star.TextColor3 = Rarity.NormalColor', view)
        self.assertIn('"MonsterAggressive", "MonsterRarity"', view)
        self.assertIn('model:GetAttribute("NpcSlug") == nil', view)
        self.assertIn('model:GetAttribute("MonsterAggressive") == true or (number.Visible and rarityColor ~= nil)', view)


if __name__ == '__main__':
    unittest.main()
