"""M752: Part fire authoring, runtime compiler and existing orientation lifecycle."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree as ET
import test_m713_block_fire as fixture
from test_m390_location_composite_runtime import item

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class PartFireM752(unittest.TestCase):
    def test_native_authoring_and_transfer(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable; Studio acceptance required')
        block = read('system/studio-plugin/fire-tuner/fire_block.lua')
        block = block.replace('__GAME1_BLOCK_PROFILE__',
                              'dofile("src/shared/world/BlockFireProfile.luau")')
        block = block.replace('if bone:IsA("Bone") then bone.TransformedWorldCFrame else bone.CFrame',
                              'bone:IsA("Bone") and bone.TransformedWorldCFrame or bone.CFrame')
        block = block.replace('if game.CreatorType == Enum.CreatorType.Group then Enum.AssetCreatorType.Group else Enum.AssetCreatorType.User',
                              '(game.CreatorType == Enum.CreatorType.Group and Enum.AssetCreatorType.Group or Enum.AssetCreatorType.User)')
        block = block.replace('enabled = if #previews > 0 then previews[1].Flame.Enabled elseif old[1] then old[1].Enabled else true',
                              'if #previews > 0 then enabled = previews[1].Flame.Enabled elseif old[1] then enabled = old[1].Enabled else enabled = true end')
        block = block.replace('if bone.Name == "fireplace_01_socket" then "fireplace" else "campfire"',
                              'bone.Name == "fireplace_01_socket" and "fireplace" or "campfire"')
        for name in ('anchors', 'count'):
            block = block.replace(f'{name} += 1', f'{name} = {name} + 1')
        # Reuse the production controller fixture's Instance/CFrame doubles;
        # only adapt Luau syntax, not the creation or ownership logic.
        prefix = read('system/verify/world_effect_cpu_m720.lua').split('local function flame(model,enabled)', 1)[0]
        portable = read('system/studio-plugin/modules/StudioPlacedRigBoneEffects.luau')
        portable = portable.split('local function boneKey(', 1)[0] + '\nreturn BoneEffects\n'
        portable = re.sub(r'(item): Instance', r'\1', portable).replace('): boolean', ')')
        portable = portable.replace('flames += 1', 'flames = flames + 1')
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)
            (p/'block.lua').write_text(block, encoding='utf-8')
            (p/'portable.lua').write_text(portable, encoding='utf-8')
            (p/'editor.lua').write_text(prefix + read('system/verify/part_fire_m752.lua'), encoding='utf-8')
            subprocess.run([lua, str(p/'editor.lua'), str(p/'block.lua'), str(p/'portable.lua')], cwd=ROOT, check=True, timeout=30)

    def test_runtime_compiler_preserves_part_fire(self):
        f = fixture.BlockFireM713('test_exact_native_emitter_survives_compiler')
        f.setUp()
        try:
            ws = f.tree.find('./Item[@class="Workspace"]')
            part = item(ws,'Part','DecorativeFire','PARTFIRE')
            visual = next(n for n in f.model.iter('Item') if n.get('referent') == 'VISUAL')
            for i, owner in enumerate((part, visual)):
                anchor = item(owner, 'Attachment', 'Game1FireDirectionBlock', f'PARTANCHOR{i}')
                emitter = item(anchor, 'ParticleEmitter', 'Game1BlockFire', f'PARTEMITTER{i}')
                ET.SubElement(ET.SubElement(emitter.find('Properties'),'Content',name='TextureContent'),'uri').text='rbxassetid://123456'
            checked, built, runtime = f.compile()
            self.assertEqual(checked['blockFireCount'], 3)
            self.assertEqual(fixture.inventory(runtime), fixture.inventory(f.tree))
            self.assertEqual(next(n for n in runtime.iter('Item') if n.get('referent') == 'VISUAL').get('class'), 'Part')
            item(part, 'Fire', 'LegacyFire', 'DUP')
            with self.assertRaisesRegex(ValueError, 'legacy Fire coexist'):
                fixture.inventory(f.tree)
        finally:
            f.doCleanups()

    def test_editor_and_install_wiring(self):
        source = read('system/studio-plugin/fire-tuner/fire_bone.lua')
        self.assertIn('Block.find(currentTarget)', source)
        self.assertIn('Block.align(currentTarget,currentBlock.Parent)', source)
        self.assertIn('Block.apply(currentBlock,currentTarget,currentBlock.Parent,s)', source)
        self.assertIn('createBlock(currentTarget,profile.settings,profile.enabled == true)', source)
        self.assertIn('Create Fire on Bone / Part (world up)', source)
        self.assertIn('Orb.find(currentBone)', source)
        self.assertIn('Fire Tuner M752 installed', read('system/studio-plugin/install-fire-tuner.ps1'))


if __name__ == '__main__':
    unittest.main()
