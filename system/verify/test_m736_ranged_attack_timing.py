"""Ranged cadence regression through production Luau adapter and shared timeline.
Replaces M736's legacy standalone Lua adapter fixture; Node/luau-web is required.
Native Studio and published Runtime are separate acceptance checks.
"""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]

class RangedAttackTiming(unittest.TestCase):
    def test_production_cadence_and_ranged_retreat(self):
        subprocess.run(["node", "system/verify/monster_attack_cadence_runtime.mjs"],
                       cwd=ROOT, check=True, timeout=30)

if __name__ == "__main__":
    unittest.main()
