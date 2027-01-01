"""One-mesh atlas resolution alternatives preserve all IDs and explicit choices."""
import json
from pathlib import Path
import sys
import unittest
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.monster_mesh_appearance import active_textures
from services.studio_asset_sync import StudioAssetSyncService


def texture(size, timestamp, asset):
    slot = f'wooden_guardian_02_{size}x{size}_atlas'
    return dict(slot=slot, source_path=f'assets/{slot}.png', updated_at=timestamp,
                asset_id=asset, sha256='same', published_sha256='same')


class AtlasResolutionChoice(unittest.TestCase):
    def setUp(self):
        self.old = texture(1024, 1, '100')
        self.new = texture(512, 2, '200')
        self.row = dict(slug='wooden_guardian_02', meshParts=['body'], textures=[self.old, self.new],
                        meshAppearance={}, skeleton_json=json.dumps({'meshes':[{'name':'body'}]}))

    def test_latest_variant_is_only_active_atlas(self):
        self.assertEqual(active_textures(self.row), [self.new])
        self.assertEqual(len(self.row['textures']), 2)
        self.old['updated_at'] = 3
        self.assertEqual(active_textures(self.row), [self.old])

    def test_explicit_choice_always_wins(self):
        self.row['meshAppearance'] = {'body': {'appearanceMode':'material_atlas','textureSlot':self.old['slot']}}
        self.assertEqual(active_textures(self.row), [self.old])

    def test_no_guess_for_unrelated_tied_or_multi_mesh(self):
        self.new['updated_at'] = 1
        self.assertEqual(active_textures(self.row), self.row['textures'])
        self.new['updated_at'] = 2
        self.new['source_path'] = 'assets/other_512x512_atlas.png'
        self.assertEqual(active_textures(self.row), self.row['textures'])
        self.new['source_path'] = 'assets/wooden_guardian_02_512x512_atlas.png'
        self.row['meshParts'] = ['body','eyes']
        self.assertEqual(active_textures(self.row), self.row['textures'])


if __name__ == '__main__':
    unittest.main()

