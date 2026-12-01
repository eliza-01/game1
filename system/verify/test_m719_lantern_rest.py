"""M719: one shared gravity pose; authoring persists the rest transform for LOD."""
from pathlib import Path
import shutil, subprocess, unittest
from xml.etree import ElementTree as ET
import test_m398_runtime_painter_physics as painter
from test_m390_location_composite_runtime import item, snapshot, AXES
ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

class LanternRestM719(unittest.TestCase):
    def test_actual_shared_math_and_editor_batch(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,'system/verify/landscape_suspension_m719.lua'],cwd=ROOT,check=True,timeout=30)

    def test_single_source_and_explicit_editor_only(self):
        editor=read('system/studio-plugin/fire-tuner/fire_suspension.lua')
        ui=read('system/studio-plugin/fire-tuner/fire_bone.lua')
        installer=read('system/studio-plugin/install-fire-tuner.ps1')
        runtime=read('src/client/world/LandscapeSwayController.luau')
        self.assertIn('Pose.GravityPose(model, anchor, pivot)',editor)
        self.assertIn('local gravityPose = Pose.GravityPose',runtime)
        self.assertNotIn('local function alignToGravity',runtime+editor)
        self.assertIn('LandscapeSuspensionPose.luau',installer)
        self.assertEqual(editor.count('__GAME1_SUSPENSION_POSE__'),1)
        self.assertEqual(ui.count('__GAME1_SUSPENSION_MODULE__'),1)
        self.assertIn('"Sync hanging lanterns"',ui)
        action=ui.split('addExplicitCreate("Sync hanging lanterns"',1)[1].split('addSection(',1)[0]
        self.assertLess(action.index('RunService:IsEdit()'),action.index('Suspension.Sync'))
        for forbidden in ('Heartbeat','RenderStepped','Instance.new','SetAttribute','PivotOffset ='):
            self.assertNotIn(forbidden,editor)

    def test_saved_rest_transforms_survive_runtime_xml(self):
        fixture=painter.PainterRuntime('test_compiles_painter_without_losing_effects_or_changing_authoring')
        fixture.setUp()
        try:
            tree=ET.parse(fixture.source)
            model=next(n for n in tree.iter('Item') if n.get('referent')=='LAMP')
            for name, ref in [('LandscapeAttachmentLine','LINE'),('LandscapeSwayTarget','TARGET')]:
                part=item(model,'Part',name,ref)
                props=part.find('Properties')
                ET.SubElement(props,'bool',name='Anchored').text='true'
                for key in ('CanCollide','CanTouch','CanQuery'):
                    ET.SubElement(props,'bool',name=key).text='false'
            transforms={'CARRIER':[0,7,0,1,0,0,0,1,0,0,0,1],
                        'VISUAL':[0,5,0,1,0,0,0,1,0,0,0,1],
                        'LINE':[0,8.5,0,0,1,0,-1,0,0,0,0,1],
                        'TARGET':[0,5,0,1,0,0,0,1,0,0,0,1]}
            rows=snapshot(model)
            for n in model.iter('Item'):
                ref=n.get('referent')
                if ref not in transforms: continue
                props=n.find('Properties'); old=props.find('./CoordinateFrame[@name="CFrame"]')
                if old is not None: props.remove(old)
                cf=ET.SubElement(props,'CoordinateFrame',name='CFrame')
                for k,v in zip(AXES,transforms[ref]): ET.SubElement(cf,k).text=str(v)
                name=props.findtext('./string[@name="Name"]')
                next(r for r in rows if r['name']==name)['cframe']=transforms[ref]
                if props.find('./Vector3[@name="size"]') is None:
                    size=ET.SubElement(props,'Vector3',name='size')
                    for k,v in zip('XYZ',(2,2,2)): ET.SubElement(size,k).text=str(v)
            fixture.external['hierarchy']=rows
            fixture.external['pivotEvidence']['modelPivot']=transforms['CARRIER']
            tree.write(fixture.source,encoding='utf-8',xml_declaration=True)
            selected=fixture.rows(); builder=painter.RuntimePlaceBuilder(fixture.root)
            report=builder.inspect(selected,fixture.settings)
            result=builder.prepare(selected,expected_sha=report['sourceSha256'],snapshot_id=189,catalog_digest='m719',settings=fixture.settings)
            compiled=ET.parse(result['runtimePath'])
            for ref,expected in transforms.items():
                node=next(n for n in compiled.iter('Item') if n.get('referent')==ref)
                cf=node.find('./Properties/CoordinateFrame[@name="CFrame"]')
                self.assertEqual([float(cf.findtext(k)) for k in AXES],expected)
            self.assertEqual(fixture.source.read_bytes(),Path(result['backupPath']).read_bytes())
        finally: fixture.doCleanups()
if __name__=='__main__': unittest.main()
