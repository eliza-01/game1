from pathlib import Path
import unittest
import json
from PIL import Image
from unittest.mock import patch
import test_m790_monster_tint_profiles as fixture
from services import monster_evolution as evolution
from services.texture_atlas_registry import parse_filename

class RarityAtlas(unittest.TestCase):
    setUp=fixture.TintProfiles.setUp
    payload_for=fixture.TintProfiles.payload_for
    def edit(self,op,**kw):
        base=self.store.get('guardian')
        return evolution.edit_rarity_atlas(self.store,op,dict(baseMonsterId='guardian',baseRevision=base['revision'],**kw))
    def projection(self):
        text=(self.root/'src/server/monster/MonsterTintRegistry.luau').read_text();return json.loads(text.split('JSONDecode([==[',1)[1].split(']==])')[0])
    def test_atlas_mode_persistence_and_fallback(self):
        p=self.payload_for(enabled=True);evolution.save(self.store,p)
        self.assertEqual(evolution.catalog(self.store)['bases'][0]['appearanceMode'],'tint')
        self.edit('mode',mode='atlas')
        self.assertEqual(self.projection()['modes']['guardian'],'atlas');self.assertEqual(self.projection()['atlasProfiles'],{})
        file=self.root/'guardian_4x4_atlas_rare.png';Image.new('RGBA',(4,4),(1,2,3,255)).save(file)
        self.edit('import',sourcePaths=[str(file)])
        row=evolution.catalog(self.store)['bases'][0]['rarityAtlases'][0]; self.assertFalse(row['ready']); self.assertEqual(self.projection()['atlasProfiles'],{})
        with self.store.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET published_id='765',published_sha256=source_sha256 WHERE id=?",(row['variantId'],))
        evolution.export_runtime(self.store); z=self.projection();self.assertEqual(set(z['atlasProfiles']['guardian']),{'rare'}); self.assertEqual(z['atlasProfiles']['guardian']['rare']['atlases']['body']['replacementAssetId'],'765')
        self.assertEqual(z['profiles']['guardian']['common']['revision'],1)
        self.edit('mode',mode='tint');self.assertEqual(self.projection()['atlasProfiles'],{});self.assertEqual(self.projection()['profiles']['guardian']['common']['revision'],1)
        self.edit('mode',mode='atlas');self.assertEqual(self.projection()['atlasProfiles']['guardian']['rare']['atlases']['body']['replacementAssetId'],'765')
        self.edit('remove',tier='rare',slot='body');self.assertEqual(self.projection()['atlasProfiles'],{})
        self.assertEqual(self.store.atlases.get_variant(row['variantId'])['published_id'],'765')
    def test_filename_validation_and_source_change(self):
        self.assertEqual(parse_filename('wolf_01_256x256_atlas_hero.png')['atlasKey'],'wolf_01_atlas_hero')
        self.assertIsNone(parse_filename('wolf_01_256x256_atlas_legendary.png'))
        self.edit('mode',mode='atlas')
        file=self.root/'other_4x4_atlas_rare.png';Image.new('RGB',(4,4)).save(file)
        with self.assertRaisesRegex(ValueError,'expected'):self.edit('import',sourcePaths=[str(file)])
        file=self.root/'guardian_4x4_atlas_rare.png';Image.new('RGB',(8,8)).save(file)
        with self.assertRaisesRegex(ValueError,'filename says'):self.edit('import',sourcePaths=[str(file)])
        Image.new('RGB',(4,4)).save(file);self.edit('import',sourcePaths=[str(file)])
        row=evolution.catalog(self.store)['bases'][0]['rarityAtlases'][0]
        with self.store.connect() as db:
            db.execute("UPDATE texture_atlas_variants SET published_id='765',published_sha256=source_sha256 WHERE id=?",(row['variantId'],))
            db.execute("UPDATE monster_textures SET asset_id='999',revision=revision+1")
        self.store.export();self.assertEqual(self.projection()['atlasProfiles'],{});self.assertFalse(evolution.catalog(self.store)['bases'][0]['rarityAtlases'][0]['fresh'])
if __name__=='__main__':unittest.main()
