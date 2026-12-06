"""M768: actual alignment policy with engine doubles; native Studio remains open."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import re

ROOT = Path(__file__).resolve().parents[2]
MODULES = ROOT / 'system/studio-plugin/modules'

class LocationCarrierScale(unittest.TestCase):
    def test_alignment_policy_on_operator_fixture_and_regressions(self):
        lua = shutil.which('lua') or shutil.which('texlua')
        if not lua:
            self.skipTest('Lua CLI unavailable; Studio acceptance still required')
        src = (MODULES/'StudioLocationPlacedGeometry.luau').read_text(encoding='utf8')
        body = src[src.index('local function visuals('):src.index('return table.freeze(Geometry)')]
        # Function type annotations only. Preserve every executable expression.
        body = re.sub(r':\s*(?:\{Vector3\}|\{MeshPart\}|Model|MeshPart|BasePart|Vector3|CFrame|number|boolean)\??(?=\s*[,\)\n])', '', body)
        fixture = (ROOT/'system/verify/location_carrier_scale_m768.lua').read_text(encoding='utf8').replace('-- MODULE', body)
        with tempfile.TemporaryDirectory() as td:
            path = Path(td)/'test.lua'
            path.write_text(fixture, encoding='utf8')
            result = subprocess.run([lua, str(path)], capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        self.assertIn('11 scenarios passed', result.stdout)

    def test_only_shared_location_policy_owns_new_branch(self):
        geometry = (MODULES/'StudioLocationPlacedGeometry.luau').read_text(encoding='utf8')
        self.assertIn('previous:GetScale() * visualRatio', geometry)
        self.assertIn('sameRatio(carrierRatio, rootRatio)', geometry)
        self.assertIn('sameRatio(carrierRatio, visualRatio)', geometry)
        self.assertIn('verifyMultipart(previous, placed)', geometry)
        self.assertNotIn('ground_torch', geometry)
        for name, check, call in (
            ('DecoPlacedAssetSync.luau', 'History.VerifyChildren(previousPublished,previousChildren,true)', 'Geometry.Align(stage,previousPublished,model)'),
            ('StudioPlaceRegistrySync.luau', 'History.VerifyChildren(previous,oldParts,true)', 'Geometry.Align(stage,previous,root)')):
            src = (MODULES/name).read_text(encoding='utf8')
            self.assertLess(src.index(check), src.index(call))
            self.assertLess(src.index(call), src.index('BoneEffects.CopyToIncoming(', src.index(call)))
            self.assertLess(src.index(call), src.index('RigSwap.Prepare(', src.index(call)))
        self.assertNotIn('StudioLocationPlacedGeometry', (MODULES/'StudioRealEstatePlacedVisualSync.luau').read_text(encoding='utf8'))

if __name__ == '__main__':
    unittest.main()
