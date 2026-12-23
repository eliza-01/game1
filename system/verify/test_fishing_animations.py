"""Fishing filenames, mixed owner scan, Common publication and registry projection."""
import tempfile
import subprocess
import shutil
import unittest
from pathlib import Path
from test_m470_versioned_common_animation_pipeline import setup
from animation_core.common import classify_animation, filename_rule_catalog, normalize_manual_binding

STATES = ("control", "end", "fly", "pull", "wait")
OWNERS = ("human_male", "human_female", "human_common")

class FishingAnimations(unittest.TestCase):
    def test_strict_names(self):
        for owner in OWNERS:
            for slot in STATES:
                for version in (1, 2, 999):
                    for suffix in (".rbxm", ".rbxmx"):
                        row = classify_animation(Path(f"{owner}_fishing_{slot}_{version:02d}{suffix}"), owner)
                        self.assertEqual((row["scope"], row["slot"], row["variant"], row["looped"], row["priority"]),
                                         ("fishing", slot, version, slot == "wait", "Action"))
                self.assertIsNone(classify_animation(Path(f"{owner}_fishing_{slot}_01.rbxm"), "other"))
            self.assertEqual({r["state"] for r in filename_rule_catalog(owner) if r["scope"] == "fishing"}, set(STATES))
        for name in ("human_common_fishing_control.rbxm", "human_common_fishing_control_00.rbxm",
                     "human_common_fishing_control_001.rbxm", "human_common_fishing_control_1000.rbxm",
                     "human_common_fishing_fake_01.rbxm", "human_common_fishing_wait_01.animation.json",
                     "fishing_control_01.rbxm", "human_other_fishing_control_01.rbxm"):
            self.assertIsNone(classify_animation(Path(name)), name)
        for args in (("weapon", "wait", 1), ("", "fake", 1), ("", "wait", 0), ("", "wait", True)):
            with self.assertRaises(ValueError):
                normalize_manual_binding("fishing", *args)

    def test_mixed_scan_and_registry(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            store = setup(root)
            inbox = root / "inbox"
            inbox.mkdir()
            for owner in OWNERS:
                for slot in STATES:
                    name = f"{owner}_fishing_{slot}_01.rbxm"
                    (inbox/name).write_bytes(name.encode())
            preview = store.preview_folder("human_male", str(inbox))
            self.assertEqual(len(preview["items"]), 15)
            self.assertEqual({r["ownerCharacterId"] for r in preview["items"]}, set(OWNERS))
            self.assertEqual(store.register_selected("human_male", str(inbox), preview["items"])["count"], 15)
            with store.connect() as db:
                rows = db.execute("SELECT id,source_path FROM animation_clips ORDER BY id").fetchall()
                self.assertEqual(len(rows), 15)
                for i, row in enumerate(rows):
                    self.assertIn("/animations/fishing/fishing_", row["source_path"])
                    self.assertTrue((root/row["source_path"]).is_file())
                    db.execute("UPDATE animation_clips SET asset_id=?,published_sha256=sha256,moderation_state='Approved' WHERE id=?",
                               (str(800000+i), row["id"]))
            data = store.export()
            self.assertEqual(len(data["bindings"]), 15)
            for owner in OWNERS[:2]:
                snap = store.snapshot(owner)
                self.assertEqual({x["slot"] for x in snap["items"]}, set(STATES))
                self.assertEqual({x["slot"] for x in snap["inherited"]}, set(STATES))
                self.assertTrue(all(x["overriddenByCommon"] for x in snap["items"]))
                self.assertEqual({r["slot"] for r in snap["slotCatalog"]["fishing"]}, set(STATES))
            registry = (root/"src/shared/character/CharacterAnimationRegistry.luau").read_text("utf8")
            self.assertIn('["fishing"]=', registry)
            self.assertEqual(registry.count("fishing = table.freeze({"), 2)
            for owner in OWNERS:
                for slot in STATES:
                    self.assertIn(f"{owner}__fishing__{slot}__01", registry)
            node=shutil.which("node")
            if node:
                subprocess.run([node, str(Path(__file__).with_name("fishing_animations.mjs")), str(root/"src/shared/character/CharacterAnimationRegistry.luau")], check=True)

if __name__ == "__main__":
    unittest.main()
