"""Headless FBX analysis and preparation must isolate the Host Agent console."""
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "system/control-center"))
import character_analysis


class BlenderProcessIsolation(unittest.TestCase):
    def test_isolated_process(self):
        temp = Path("isolated-test")
        with patch.object(character_analysis.subprocess, "run") as run:
            character_analysis._run_blender(["blender", "--background"], temp, 180)
        opts = run.call_args.kwargs
        self.assertEqual(opts["stdin"], subprocess.DEVNULL)
        self.assertEqual(opts["creationflags"], getattr(subprocess, "CREATE_NO_WINDOW", 0))
        self.assertEqual(opts["env"]["BLENDER_USER_RESOURCES"], str(temp / "blender_resources"))
        self.assertTrue(opts["capture_output"])
        self.assertEqual(opts["timeout"], 180)
        self.assertEqual(opts["encoding"], "utf-8")


if __name__ == "__main__":
    unittest.main()
