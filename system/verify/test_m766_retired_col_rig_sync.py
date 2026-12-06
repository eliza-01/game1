"""M766: historical COL graph reproduction, no hierarchy whitelist bypass."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MODULES = ROOT / 'system/studio-plugin/modules'

class RetiredColRigSync(unittest.TestCase):
    def test_comparison_uses_one_cloud_load_and_same_strict_validator(self):
        loader = (MODULES/'DecoAssetLoader.luau').read_text()
        body = loader.split('function DecoAssetLoader:loadHistoricalRigForComparison',1)[1]
        self.assertEqual(body.count('self:loadForMeshInventory('),1)
        self.assertIn('if compare and hasRetiredCollider(rigManifest) then',body)
        self.assertIn('legacy = model:Clone()',body)
        self.assertIn('pcall(compare, model)',body)
        self.assertIn('compare(prior)',body)
        self.assertLess(body.index('SkinConnection.Connect(prior'),body.index('RetiredCleanup.CleanLocation(prior)'))
        self.assertLess(body.index('Carrier.Validate(prior'),body.index('compare(prior)'))
        self.assertIn('prior:Destroy()',body)
        self.assertNotIn('Publish',body.replace('PublishedRigNormalize',''))
        for filename,token in [('DecoPlacedAssetSync.luau','History.VerifyChildren(previousPublished,previousChildren,true)'),('StudioPlaceRegistrySync.luau','History.VerifyChildren(previous,oldParts,true)')]:
            src=(MODULES/filename).read_text()
            self.assertLess(src.index(token),src.index('RigSwap.Prepare('))
            self.assertIn('BoneEffects.CopyToIncoming(',src)

    def test_retirement_removes_only_joints_with_removed_endpoints(self):
        cleanup=(MODULES/'StudioRetiredColMeshCleanup.luau').read_text().split('function Cleanup.CleanLocation',1)[1].split('function Cleanup.CleanLegacyAssetTree',1)[0]
        self.assertIn('child:IsA("JointInstance") or child:IsA("WeldConstraint")',cleanup)
        self.assertIn('obsolete[child.Part0] or obsolete[child.Part1]',cleanup)

    def test_actual_loader_control_flow_with_mock_graph(self):
        lua=shutil.which('lua') or shutil.which('texlua')
        if not lua: self.skipTest('Lua CLI unavailable; Studio still required')
        src=(MODULES/'DecoAssetLoader.luau').read_text()
        body=src[src.index('local function hasRetiredCollider'):src.index('\nreturn DecoAssetLoader')]
        # Only Luau syntax adaptations; the production branching is executed.
        body=body.replace('(manifest: any): boolean','(manifest)')
        body=body.replace('(modelId: string, slug: string,\n    rigManifest: any, rigChoice: string?, compare: ((Model) -> ())?): Model','(modelId, slug, rigManifest, rigChoice, compare)')
        body=body.replace('local legacy: Model? = nil','local legacy = nil').replace('legacy :: Model','legacy')
        body=body.replace('local weldName = if RetiredCleanup.IsRetiredName(part.Name) then "LocationRigWeld" else "LocationSkinWeld"','local weldName = RetiredCleanup.IsRetiredName(part.Name) and "LocationRigWeld" or "LocationSkinWeld"')
        fixture=(ROOT/'system/verify/rig_col_history_m766.lua').read_text().replace('-- MODULE',body)
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'test.lua';file.write_text(fixture,encoding='utf8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
