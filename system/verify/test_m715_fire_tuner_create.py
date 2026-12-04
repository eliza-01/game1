"""M714 cloud probe retired in M715: authored native texture is not gated by network fetch."""
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[2]
class TextureAuthoringM715(unittest.TestCase):
    def test_create_without_cloud_probe(self):
        text = (ROOT/'system/studio-plugin/fire-tuner/fire_block.lua').read_text(encoding='utf-8')
        fn = text.split('function Block.create(',1)[1]
        self.assertNotIn('PreloadAsync',text)
        self.assertNotIn('Block.verifyTexture',text)
        self.assertIn('normalizedTexture(Block.texture())',fn)
        self.assertLess(fn.index('normalizedTexture(Block.texture())'),fn.index('Block.stage('))
        self.assertLess(fn.index('plan.anchor.Parent = bone'),fn.index('fire:Destroy()'))
    def test_existing_fire_is_not_recreated(self):
        text = (ROOT/'system/studio-plugin/fire-tuner/fire_block.lua').read_text(encoding='utf-8')
        fn = text.split('function Block.create(',1)[1]
        self.assertLess(fn.index('return existing'),fn.index('Block.stage('))
        self.assertIn('Block.apply(existing,bone,existing.Parent,settings)',fn)
    def test_normal_editor_workflow(self):
        text = (ROOT/'system/studio-plugin/fire-tuner/fire_bone.lua').read_text(encoding='utf-8')
        self.assertIn('addExplicitCreate("Create Fire on Bone / Part (world up)"',text)
        self.assertIn('createBlock(bone,nil,nil)',text)
        self.assertIn('createBlock(currentTarget,profile.settings,profile.enabled == true)',text)
        for removed in ('replacePlacedTorches','Create / replace selected torch Fire','Replace all placed ground torch Fires','Apply selected profile to ALL placed torches','Block.verifyTexture'):
            self.assertNotIn(removed,text)
if __name__ == '__main__': unittest.main()
