"""M767 historical comparison only; Studio Sync remains a native acceptance gate."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MODULES = ROOT / 'system/studio-plugin/modules'

class HistoricalSkinWeld(unittest.TestCase):
    def test_only_historical_swaps_opt_in(self):
        scoped = (MODULES/'DecoPlacedAssetSync.luau').read_text(encoding='utf8')
        registry = (MODULES/'StudioPlaceRegistrySync.luau').read_text(encoding='utf8')
        self.assertIn('History.VerifyChildren(previousPublished,previousChildren,true)', scoped)
        self.assertIn('History.VerifyChildren(previous,oldParts,true)', registry)
        self.assertIn('pcall(History.VerifyChildren, published, rigChildren(model))', scoped)
        self.assertIn('History.VerifyChildren(oldPublished, rigChildren(model))', scoped)
        for src, call in ((scoped, 'History.VerifyChildren(previousPublished,previousChildren,true)'), (registry, 'History.VerifyChildren(previous,oldParts,true)')):
            self.assertLess(src.index(call), src.index('Geometry.Align(', src.index(call)))
            self.assertLess(src.index(call), src.index('RigSwap.Prepare(', src.index(call)))

    def test_production_verifier_on_reported_and_negative_graphs(self):
        lua = shutil.which('lua') or shutil.which('texlua')
        if not lua: self.skipTest('Lua CLI unavailable; Studio still required')
        src = (MODULES/'StudioPublishedMeshHistory.luau').read_text(encoding='utf8')
        body = src[src.index('local function sameFrame('):src.index('-- An untagged historic MeshPart')]
        # Only syntax adaptation; leave comparison control flow and conditions intact.
        body = body[:body.index('function Inventory.Provenance(')] + body[body.index('function Inventory.VerifyChildren('):]
        for a,b in [('(a: CFrame, b: CFrame): boolean','(a, b)'), ('(oldPublished: Model, children: {Instance}, historicalSkin: boolean?)','(oldPublished, children, historicalSkin)'), ('(roots: {Instance}): {[string]: number}','(roots)'), ('(item: Instance, prefix: string, names: string)','(item, prefix, names)'), ('(item: Instance, prefix: string)','(item, prefix)'), ('mismatchDetails(): string','mismatchDetails()'), ('(roots: {Instance})','(roots)')]:
            body=body.replace(a,b)
        fixture=(ROOT/'system/verify/rig_skin_history_m767.lua').read_text(encoding='utf8').replace('-- MODULE',body)
        with tempfile.TemporaryDirectory() as td:
            file=Path(td)/'test.lua';file.write_text(fixture,encoding='utf8')
            result=subprocess.run([lua,str(file)],capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertIn('13 scenarios passed',result.stdout)

if __name__ == '__main__': unittest.main()
