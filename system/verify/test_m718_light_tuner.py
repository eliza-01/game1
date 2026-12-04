"""M718: all native light types, Part/Bone authoring and compiled geometry preservation."""
from pathlib import Path
from xml.etree import ElementTree as ET
import unittest
import test_m390_location_composite_runtime as fixtures
from test_m390_location_composite_runtime import item, snapshot
ROOT = Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

class LightTunerM718(unittest.TestCase):
    def test_native_authoring_and_presets(self):
        ui=read('system/studio-plugin/fire-tuner/fire_bone.lua')
        bind=ui.split('local function bindSelected()',1)[1].split('selectButton.MouseButton1Click',1)[0]
        for name in ('PointLight','SpotLight','SurfaceLight'):
            self.assertIn('"'+name+'"',ui)
        self.assertIn('target:IsA("BasePart")',bind)
        self.assertIn('target:IsA("Light")',bind)
        self.assertNotIn('Instance.new(',bind)
        create=ui.split('local function createLight(className)',1)[1].split('local function createFirefly',1)[0]
        self.assertLess(create.index('if existing then'),create.index('Instance.new(className)'))
        self.assertIn('light.Parent = target',create)
        self.assertIn('light:SetAttribute("Game1PlacedPartLight",true)',create)
        self.assertIn('class = currentLight.ClassName',ui)
        self.assertIn('local className = light.class or "PointLight"',ui)
        self.assertIn('currentLight.Angle =',ui)
        self.assertIn('currentLight.Face = face',ui)
        self.assertIn('if validTarget() and (type(data.block)',ui)
        self.assertIn('if currentBone then\n        -- Explicit preset selection',ui)
        self.assertIn('if type(data.orb) == "table" then',ui)

    def test_part_lights_preserved_in_runtime_xml(self):
        # Reuse actual compiler fixture rather than a second mock compiler.
        fixture=fixtures.CompositeRuntime('test_effects_carrier_and_joints_survive_and_mesh_content_does_not')
        fixture.setUp()
        try:
            tree=ET.parse(fixture.source)
            root=next(n for n in tree.iter('Item') if n.get('referent')=='MODEL')
            part=next(n for n in root.iter('Item') if n.get('referent')=='VISUAL0')
            bone=next(n for n in root.iter('Item') if n.get('referent')=='BONE')
            for i,owner in enumerate((part,bone)):
                for name in ('PointLight','SpotLight','SurfaceLight'):
                    light=item(owner,name,name,f'{name}{i}')
                    props=light.find('Properties')
                    ET.SubElement(props,'float',name='Range').text='18'
                    ET.SubElement(props,'bool',name='Enabled').text='false'
                    if name!='PointLight':
                        ET.SubElement(props,'token',name='Face').text='4'
                        ET.SubElement(props,'float',name='Angle').text='120'
            fixture.rows[0]['hierarchy']=snapshot(root)
            tree.write(fixture.source,encoding='utf-8',xml_declaration=True)
            runtime,_=fixture.compile()
            for i,ref in enumerate(('VISUAL0','BONE')):
                owner=next(n for n in runtime.iter('Item') if n.get('referent')==ref)
                self.assertEqual(owner.get('class'),'Part' if i==0 else 'Bone')
                for name in ('PointLight','SpotLight','SurfaceLight'):
                    light=next(n for n in owner.findall('Item') if n.get('referent')==f'{name}{i}')
                    self.assertEqual(light.get('class'),name)
                    self.assertEqual(light.find('./Properties/float[@name="Range"]').text,'18')
                    self.assertEqual(light.find('./Properties/bool[@name="Enabled"]').text,'false')
                    if name!='PointLight':
                        self.assertEqual(light.find('./Properties/token[@name="Face"]').text,'4')
                        self.assertEqual(light.find('./Properties/float[@name="Angle"]').text,'120')
        finally: fixture.doCleanups()

    def test_scope_and_transfer_contract(self):
        portable=read('system/studio-plugin/modules/StudioPlacedRigBoneEffects.luau')
        self.assertIn('item:GetAttribute("Game1PlacedPartLight") == true',portable)
        self.assertIn('oldParts[key] ~= parent or not newParts[key]',portable)
        self.assertIn('clone.Parent = destination',portable)
        self.assertIn('destination:FindFirstChild(item.Name)',portable)
        owner=read('src/client/world/WorldEffectLod.luau')
        self.assertIn('Vector3.FromNormalId(obj.Face)',owner)
        self.assertIn('parent.Size * 0.5',owner)
        self.assertNotIn('Heartbeat',owner)
        server=read('src/server/world/HouseFireplaceService.luau')
        self.assertIn('elseif child:IsA("Light") then',server)
        self.assertIn('if #state.authoredLights > 0 then return end',server)
        self.assertIn('if authored.Parent then applyLight(authored) end',server)
        self.assertIn('for _, light in ipairs(state.authoredLights) do',server)

if __name__=='__main__': unittest.main()
