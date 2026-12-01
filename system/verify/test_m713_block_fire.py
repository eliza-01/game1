"""M713 authored torch FX: editor contract + actual offline Runtime compiler."""
import re
import base64
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree as ET
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.torch_runtime_validation import inventory
from services.location_runtime_build import RuntimePlaceBuilder
from test_m390_location_composite_runtime import item, mesh, snapshot, CFRAME
from services.location_streaming_config import DEFAULT_SETTINGS
import copy


def read(path):
    return (ROOT/path).read_text(encoding='utf-8')


class BlockFireM713(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root/'place').mkdir()
        self.source = self.root/'place/game1_runtime_source.rbxlx'
        self.tree = ET.ElementTree(ET.Element('roblox', version='4'))
        workspace = item(self.tree.getroot(),'Workspace','Workspace','WS')
        item(self.tree.getroot(),'ReplicatedStorage','ReplicatedStorage','RS')
        # Roblox serializes Workspace string attributes as a binary property.
        # Verify the runtime compiler preserves the exact opaque bytes.
        attributes={'Game1BlockFireTexture':'rbxassetid://79775950728556',
                    'Game1BlockFireProfile_campfire':'{"Width":1.35,"Rate":20}',
                    'Game1BlockFireProfile_fireplace':'{"Width":0.75,"Rate":12}'}
        def packed_string(value):
            value=value.encode('utf-8')
            return struct.pack('<I',len(value))+value
        payload=struct.pack('<I',len(attributes))+b''.join(
            packed_string(k)+b'\x02'+packed_string(v) for k,v in attributes.items())
        self.workspace_attributes=base64.b64encode(payload).decode('ascii')
        ET.SubElement(workspace.find('Properties'),'BinaryString',name='AttributesSerialize').text=self.workspace_attributes
        self.model = item(workspace,'Model','ground_torch_01__unit','MODEL')
        carrier = mesh(self.model,'rig_carrier','RIG','1001')
        mesh(self.model,'torch','VISUAL','1002')
        self.bone = item(carrier,'Bone','fire_bone','BONE')
        self.anchor = item(self.bone,'Attachment','Game1FireDirectionBlock','ANCHOR')
        self.emitter = item(self.anchor,'ParticleEmitter','Game1BlockFire','FIRE')
        self.content = ET.SubElement(ET.SubElement(self.emitter.find('Properties'),'Content',name='TextureContent'),'uri')
        self.content.text = 'rbxassetid://123456'
        ET.SubElement(self.emitter.find('Properties'),'bool',name='Enabled').text='true'
        ET.SubElement(self.emitter.find('Properties'),'float',name='Rate').text='16'
        ET.SubElement(self.emitter.find('Properties'),'NumberSequence',name='Size').text='0 .55 0 1 .068 0'
        item(self.bone,'PointLight','FireLight','LIGHT')
        # Unrelated smoke and legacy campfire are not affected by the new contract.
        item(self.bone,'ParticleEmitter','smoke','SMOKE')
        campfire = item(workspace,'Model','campfire_01','CAMP')
        campbone = item(mesh(campfire,'rig_carrier','CAMP_RIG','2001'),'Bone','fire_socket','CAMP_BONE')
        item(campbone,'Fire','LegacyFire','CAMP_FIRE')
        self.settings = copy.deepcopy(DEFAULT_SETTINGS)
        self.settings['modes']={'ground_torch_01':'full'}

    def compile(self):
        self.tree.write(self.source,encoding='utf-8',xml_declaration=True)
        rows=[{'slug':'ground_torch_01','path':'Workspace.ground_torch_01__unit',
               'placementId':'P1','meshId':'1002','hierarchy':snapshot(self.model),
               'pivotEvidence':{'modelPivot':list(CFRAME)},'issues':[],'duplicateId':False,'ambiguous':False}]
        compiler=RuntimePlaceBuilder(self.root)
        checked=compiler.inspect(rows,self.settings)
        build=compiler.prepare(rows,expected_sha=checked['sourceSha256'],snapshot_id=713,
                               catalog_digest='test',settings=self.settings)
        return checked,build,ET.parse(build['runtimePath'])

    def test_exact_native_emitter_survives_compiler(self):
        checked,build,runtime=self.compile()
        self.assertEqual(checked['blockFireCount'],1)
        self.assertEqual(build['blockFireTextureIds'],['123456'])
        self.assertEqual(inventory(self.tree),inventory(runtime))
        self.assertEqual(runtime.findtext('./Item[@class="Workspace"]/Properties/BinaryString[@name="AttributesSerialize"]'),self.workspace_attributes)
        self.assertTrue(any(x.get('referent')=='CAMP_FIRE' for x in runtime.iter('Item')))
        self.assertTrue(any(x.get('referent')=='LIGHT' for x in runtime.iter('Item')))
        self.assertEqual(self.source.read_bytes(),Path(build['backupPath']).read_bytes())

    def test_local_texture_and_preview_rejected(self):
        self.content.text='rbxtemp://preview.png'
        with self.assertRaisesRegex(ValueError,'published Image Asset ID'):
            self.compile()
        self.content.text='rbxassetid://123456'
        item(self.bone,'Attachment','TorchBlockPreview','PREVIEW')
        with self.assertRaisesRegex(ValueError,'Temporary torch preview'):
            self.compile()

    def test_legacy_and_duplicate_rejected(self):
        old=item(self.bone,'Fire','FireFX','OLD')
        with self.assertRaisesRegex(ValueError,'legacy Fire coexist'):
            inventory(self.tree)
        self.bone.remove(old)
        item(self.bone,'Attachment','Game1FireDirectionBlock','DUPLICATE')
        with self.assertRaisesRegex(ValueError,'duplicate or incomplete'):
            inventory(self.tree)

    def test_legacy_texture_serialization_and_conflict(self):
        self.content.tag='url'
        self.content.text='http://www.roblox.com/asset/?id=123456'
        self.assertEqual(inventory(self.tree)['FIRE'][0],'123456')
        ET.SubElement(self.emitter.find('Properties'),'string',name='Texture').text='rbxassetid://123457'
        with self.assertRaisesRegex(ValueError,'conflicting'):
            inventory(self.tree)

    def test_exact_mask_embedded_for_native_publication(self):
        source=read('system/studio-plugin/fire-tuner/fire_block.lua')
        alpha=re.search(r'local alpha = "([0-9a-f]+)"',source).group(1)
        image=Image.open(ROOT/'assets/authoring/fx/fx__fire__torch__block__01.png').convert('RGBA')
        self.assertEqual(image.size,(32,32))
        self.assertEqual(bytes.fromhex(alpha),image.getchannel('A').tobytes())
        self.assertEqual(source.count('CreateAssetAsync('),1)
        self.assertIn('if Block.texture() ~= "" then return Block.texture() end',source)
        self.assertIn('Enum.AssetCreatorType.Group',source)

    def test_authoring_and_runtime_contract(self):
        tuner=read('system/studio-plugin/fire-tuner/fire_bone.lua')
        block=read('system/studio-plugin/fire-tuner/fire_block.lua')
        runtime=read('src/client/world/BoneFireController.luau')
        install=read('system/studio-plugin/install-fire-tuner.ps1')
        self.assertEqual(tuner.count('__GAME1_BLOCK_MODULE__'),1)
        self.assertIn('fire_block.lua',install)
        self.assertIn('Copy-Item -LiteralPath $destination -Destination $backup',install)
        self.assertLess(tuner.index('BLOCK FIRE · TORCHES'),tuner.index('LEGACY · ROBLOX FIRE'))
        self.assertGreater(tuner.index('LEGACY · ROBLOX FIRE'),tuner.index('WORLD / TIME OF DAY'))
        self.assertIn('child.Visible = false',tuner)
        self.assertIn('Block.capture(currentBlock)',tuner)
        self.assertIn('Block.create(bone,settings,enabled)',tuner)
        self.assertNotIn('replacePlacedTorches',tuner)
        self.assertIn('Block.gameplay(bone)',block)
        profile=read('src/shared/world/BlockFireProfile.luau')
        self.assertIn('Enum.ParticleOrientation.FacingCamera',profile)
        self.assertIn('Enum.ParticleFlipbookLayout.None',profile)
        self.assertIn('emitter.Texture = texture',profile)
        self.assertLess(block.index('plan.anchor.Parent = bone'),block.index('fire:Destroy()'))
        self.assertNotIn('RunService.Heartbeat',block)
        self.assertEqual(runtime.count('RunService.Heartbeat:Connect'),1)
        self.assertIn('fire:GetAttribute("Game1BlockFire")',runtime)
        self.assertIn('CFrame.new(state.offset)',runtime)
        self.assertIn('if not fire.Enabled then deactivate(fire, state); return end',runtime)
        self.assertIn('obj:IsA("ParticleEmitter")',read('src/client/world/LocationCompositeEffects.luau'))

if __name__ == '__main__':
    unittest.main()
