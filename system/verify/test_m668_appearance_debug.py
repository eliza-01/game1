"""Published debug dock and reversible appearance isolation contract."""
from pathlib import Path
import shutil, subprocess, unittest
ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')
class AppearanceDebug(unittest.TestCase):
    def test_session_oracle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua,'system/verify/appearance_debug_m668.lua'],cwd=ROOT,check=True,timeout=15)
    def test_authorized_published_boot_and_spoiler(self):
        boot=read('src/client/init.client.luau');dock=read('src/client/dev/StudioDebugDock.luau')
        self.assertLess(boot.index('if DebugAccess.ClientAllowed() then'),boot.index('AppearanceDebugController'))
        self.assertIn('Access.ClientAllowed()',read('src/client/dev/AppearanceDebugController.luau'))
        self.assertNotIn('IsStudio()',read('src/client/dev/AppearanceDebugController.luau'))
        self.assertIn('playerGui:SetAttribute(EXPANDED, false)',dock)
        self.assertIn('if not expanded then playerGui:SetAttribute(OPEN, "") end',dock)
        self.assertIn('launcher.Visible=expanded',dock)
        self.assertIn('Game1DebugPanelOpen',read('src/client/dev/HouseSocketDebugController.luau'))
        profile=read('src/client/dev/DebugDockProfile.luau')
        self.assertEqual(profile.count('AP = '),3)
    def test_scene_lifecycle_and_source_reads(self):
        session=read('src/client/dev/AppearanceDebugSession.luau');layer=read('src/client/dev/AppearanceDebugOverrides.luau')
        self.assertEqual(session.count('Workspace:GetDescendants()'),1)
        self.assertNotIn('Heartbeat',session);self.assertNotIn('RenderStepped',session)
        for p in ('world/LocationWorldStreamer','world/HouseVisualAdapter','world/StudioLodPreviewAdapter','actor/MnpcLodController','character/animation/FacePresentation'):
            self.assertIn('DebugIdentity.Mark(',read('src/client/'+p+'.luau'))
        for p in ('world/HouseVisualAdapter','world/StudioLodPreviewAdapter','combat/StatusEffectVisuals','world/BoneOrbController'):
            self.assertIn('DebugAppearance.Get(',read('src/client/'+p+'.luau'))
        self.assertIn('DebugAppearance.RestoreClone',read('src/client/character/animation/FacePresentation.luau'))
        self.assertIn('Content.none',layer);self.assertIn('CurrentPhysicalProperties',layer)
        self.assertNotIn('CreateEditableMesh',layer)
        self.assertIn('appearanceDebugActive',read('src/client/dev/PerformanceSnapshot.luau'))
