"""Both authored hands timelines reach the same Studio/editor and game projection."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "system/control-center"))
from timeline_store import TimelineStore


class HandsDoubleHit(unittest.TestCase):
    def test_scoped_editor_and_runtime_round_trip(self):
        class Subjects:
            def list(self):
                return [{"id": f"human_{gender}", "model_asset_id": "123"} for gender in ("male", "female")]

        class Animations:
            def list_for_character(self, rig):
                return [
                    {"clip_id": f"{rig}__weapon__{weapon}__attack__01", "weapon_set": weapon,
                     "slot": "attack", "asset_id": "123", "variant": 1}
                    for weapon in ("hands", "1hs", "2hs", "bow", "dualswords")
                ]

        class Monsters:
            def list(self):
                return []

        with tempfile.TemporaryDirectory() as work:
            scratch = Path(work).resolve()
            manifest = Path("assets/manifests/attack-timelines.json")
            (scratch / manifest).parent.mkdir(parents=True)
            shutil.copyfile(ROOT / manifest, scratch / manifest)
            store = TimelineStore(scratch, Subjects(), Animations(), Monsters(), None)
            self.assertEqual(store.runtime_path.read_bytes(), (ROOT / store.runtime_path.relative_to(scratch)).read_bytes())
            by_id = {row["clipId"]: row for row in store.snapshot()["items"]}
            for gender, raw_duration in (("male", 1.5), ("female", 1.875)):
                cid = f"human_{gender}__weapon__hands__attack__01"
                row = by_id[cid]
                self.assertTrue(row["configured"])
                self.assertEqual([x["name"] for x in row["eventCatalog"]], ["HitFirst", "HitEnd"])
                self.assertAlmostEqual(row["events"]["HitFirst"]["normalizedTime"], 14 / 45)
                self.assertEqual(row["duration"], raw_duration)
                self.assertAlmostEqual(row["events"]["HitEnd"]["normalizedTime"], .69159, places=5)
                session = store.begin_editor_session(cid)
                self.assertEqual(session["eventCatalog"], row["eventCatalog"])
                for events in (
                    {"HitEnd": {"normalizedTime": .7}},
                    {"HitFirst": {"normalizedTime": .8}, "HitEnd": {"normalizedTime": .7}},
                ):
                    with self.assertRaisesRegex(ValueError, "HitFirst before HitEnd"):
                        store.save({"clipId": cid, "duration": raw_duration, "events": events})
                editor = store.update_editor_state({
                    "sessionId": session["sessionId"], "action": "set-event",
                    "eventName": "HitFirst", "normalizedTime": .315,
                })
                updated = store.save(editor)
                saved = next(x for x in updated["items"] if x["clipId"] == cid)
                self.assertTrue(saved["configured"])
                self.assertEqual(saved["events"]["HitFirst"]["normalizedTime"], .315)
                self.assertEqual(saved["events"]["HitEnd"], row["events"]["HitEnd"])
            male = "human_male__weapon__"
            self.assertEqual({x["name"] for x in by_id[male+"2hs__attack__01"]["eventCatalog"]}, {"HitEnd"})
            self.assertEqual({x["name"] for x in by_id[male+"1hs__attack__01"]["eventCatalog"]}, {"HitEnd"})
            self.assertEqual({x["name"] for x in by_id[male+"bow__attack__01"]["eventCatalog"]}, {"Release"})
            self.assertEqual({x["name"] for x in by_id[male+"dualswords__attack__01"]["eventCatalog"]}, {"HitFirst", "HitEnd"})
            self.assertIn("normalizedTime = 0.315", store.runtime_path.read_text(encoding="utf-8"))
            prior = {row["clipId"]:row for row in json.loads((ROOT / manifest).read_text(encoding="utf-8"))["timelines"]}
            after = {row["clipId"]:row for row in json.loads((scratch / manifest).read_text(encoding="utf-8"))["timelines"]}
            self.assertEqual(prior[male+"dualswords__attack__01"], after[male+"dualswords__attack__01"])
            self.assertEqual(prior[male+"2hs__attack__01"], after[male+"2hs__attack__01"])


if __name__ == "__main__":
    unittest.main()
