"""M807: tree resource HP and local three-bone presentation."""
from pathlib import Path
import json, shutil, subprocess, sys, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import gathering

class TreeImpactTests(unittest.TestCase):
    def test_actual_pose_and_lifecycle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable')
        subprocess.run([lua,'system/verify/tree_impact_m807.lua'],cwd=ROOT,check=True,timeout=10)

    def test_profile_and_authored_rig(self):
        gathering.verify()
        settings=gathering.load()
        for field,value in [('ResourceHP',0),('ResourceHP',10001),('ImpactDegrees',-1),('ImpactDurationMs',99),('ImpactSpreadDegrees',-1),('ImpactDegrees',2**53)]:
            with self.assertRaises(ValueError):gathering.validate({**settings,field:value})
        self.assertEqual(gathering.validate({**settings,'ImpactDegrees':0})['ImpactDegrees'],0)
        for key in ('ImpactDegrees','ImpactSpreadDegrees'):
            self.assertIsNone(gathering.LIMITS[key][1])
            self.assertEqual(gathering.validate({**settings,key:720})[key],720)
        manifest=json.loads((ROOT/'assets/manifests/location-assets-fbx/christmas_tree_03.json').read_text())
        carrier=next(m for m in manifest['analysis']['meshes'] if m['name']=='rig_carrier')
        self.assertEqual([(b['name'],b['parent']) for b in carrier['bones']],[('Bone',''),('Bone.001','Bone'),('Bone.002','Bone.001')])

    def test_event_and_update_path(self):
        def read(p):return (ROOT/p).read_text()
        server=read('src/server/gathering/GatheringService.luau')
        self.assertLess(server.index('if not accepted then return false end'),server.index('Sway.GatheringImpact('))
        self.assertIn('Profile.ResourceHP - progress',server)
        event=read('src/server/world/LandscapeSwayService.luau')
        self.assertIn('remote:FireClient(player, "gathering-impact", model, direction)',event)
        self.assertIn('Index.Query(contact, RADIUS)',event)
        self.assertNotIn('OnServerEvent',event)
        client=read('src/client/world/LandscapeSwayController.luau')
        self.assertEqual(client.count('RunService.RenderStepped:Connect'),1)
        self.assertIn('TreeImpact.Step(now, position, treeInRange)',client)
        self.assertIn('not TreeImpact.HasActive() and connection',client)
        visual=read('src/client/world/TreeImpactVisual.luau')
        for forbidden in ('RenderStepped','Heartbeat','GetDescendants','PivotTo','Instance.new','RemoteEvent'):
            self.assertNotIn(forbidden,visual)
        self.assertIn('local MAX_ACTIVE = 24',visual)

if __name__=='__main__':unittest.main()
