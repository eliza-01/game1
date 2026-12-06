"""Static source contracts; Roblox Instance execution requires Studio."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2] / "system/studio-plugin/modules"

class RigSyncDiagnostics(unittest.TestCase):
    def test_exact_validation_retained(self):
        src = (ROOT / "StudioPublishedMeshHistory.luau").read_text(encoding="utf8")
        self.assertIn("if actualMeshes[mid] ~= count then", src)
        self.assertIn("if actualOtherParts[className] ~= count then", src)
        self.assertIn("if actualTree[path] ~= count then", src)
        self.assertIn("if expectedTree[path] == nil then", src)
        self.assertIn('item:IsA("SurfaceAppearance") or BoneEffects.IsPortable(item)', src)
        self.assertEqual(src.count('.. mismatchDetails()'), 2)

    def test_diagnostics_bounded_and_bidirectional(self):
        src = (ROOT / "StudioPublishedMeshHistory.luau").read_text(encoding="utf8")
        body = src.split("local function mismatchDetails()", 1)[1].split("\n    end", 1)[0]
        for token in ("pairs(expectedTree)", "pairs(actualTree)", "math.min(8, #differences)", "#list < 2", "expected=%d actual=%d", "examples(oldChildren), examples(children)", "table.sort(differences)"):
            self.assertIn(token, body)
        self.assertNotIn(":Destroy()", body)
        self.assertNotIn("SetAttribute", body)

    def test_context_logged_after_cleanup_before_rethrow(self):
        src = (ROOT / "DecoPlacedAssetSync.luau").read_text(encoding="utf8")
        body = src.split("previousPublished:Destroy()", 1)[1].split("totalMeshes +=", 1)[0]
        for token in ("if not good then", "[M765][rig-sync]", "GetAttribute(INSTANCE)", "previousId", "modelId", "historicalRigChoices[model]", "error(tostring(problem))"):
            self.assertIn(token, body)

if __name__ == "__main__":
    unittest.main()
