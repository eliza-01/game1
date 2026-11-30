"""M690 authoring integration static guards; Studio owns native acceptance."""
from pathlib import Path
import json
import unittest
ROOT = Path(__file__).resolve().parents[2]

class CommonLowerTrialTest(unittest.TestCase):
    def test_lower_and_independent_speeds_and_bridge_curve(self):
        code = (ROOT/'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text()
        for marker in ('Compiler.UpperBody(run, profile.parents, lower, Enum.AnimationPriority.Action3',
                       'load("attack", attack, Enum.AnimationPriority.Action2)', 'sample({"attack", "lower"}',
                       'if upper[name] then full[name] else base[name]', 'correct(rotation)',
                       'correct(interpolate(attackPhase))', 'curveDegrees <= 0.1', 'profile.publishedLayerId',
                       'a:AdjustSpeed(rates[1]); l:AdjustSpeed(rates[2])', 'a.TimePosition - beforeA',
                       'l.TimePosition - beforeL', 'report.pairs == 105', 'folder:Destroy()',
                       'migrationApproved = false'):
            self.assertIn(marker, code)
        for marker in ('SerializeInstancesAsync', 'RequestAsync', 'FireServer'):
            self.assertNotIn(marker, code)
    def test_single_worker_and_no_obsolete_toolbar(self):
        plugin = json.loads((ROOT/'system/studio-plugin/plugin.project.json').read_text())
        self.assertIn('StudioCommonLowerTrial', plugin['tree']['modules'])
        code = (ROOT/'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        for marker in ('validateCommon(job, selected, cache, draft)', 'CommonLower.Run(profile', 'sourceVisual(row)',
                       'cache:Copy(id)', 'cache:Destroy()', 'curves[profile.bindingId] = curve', 'request("verify", verified)'):
            self.assertIn(marker, code)
        self.assertNotIn('lowerButton', code)
        self.assertNotIn('toolbar:CreateButton', code)
