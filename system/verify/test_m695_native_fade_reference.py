"""M695 changes the reference, not the pose/error acceptance budgets."""
import copy
import unittest
import test_m688_native_layer_catalog as fixtures
from services.native_layer_catalog import validate_reports


class NativeFadeReference(unittest.TestCase):
    def test_requires_new_reference_and_keeps_strict_pose_limits(self):
        job = next(j for j in fixtures.JOBS if j['role'] == 'player_lower')
        reports = fixtures.payload_for(job, 'lease')['reports']
        reports[0]['legacyFadeDeltaDegrees'] = 6.315965
        validate_reports(job, reports)
        for field, value in [('fadeReference', 'legacy-lerp'), ('fadeLocalDegrees', .501),
                             ('fadeWorldDegrees', .501), ('fadeWorldStuds', .00501),
                             ('fadeLocalStuds', .00501), ('fadePairs', 314)]:
            bad = copy.deepcopy(reports)
            bad[0][field] = value
            with self.assertRaises(ValueError):
                validate_reports(job, bad)
        bad = copy.deepcopy(reports)
        del bad[0]['fadeReference']
        with self.assertRaisesRegex(ValueError, 'native fade reference'):
            validate_reports(job, bad)

    def test_reference_independent_of_mixed_track_and_keeps_bridge_correction(self):
        text = (fixtures.ROOT / 'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text()
        self.assertIn('2 * math.atan2(weight * math.sin(angle / 2), 1 - weight + weight * math.cos(angle / 2))', text)
        self.assertIn('else relativeBlend(base[name], full[name], weight, true)', text)
        self.assertIn('else relativeBlend(base[boneName], full[boneName], weight, true)', text)
        self.assertIn('bridge.Transform = base[profile.bridge]:Lerp(bridge.Transform, weight)', text)
        self.assertIn('local ref, refWorld = snapshot()\n                    sample({fadeBase, "attack", "lower"}', text)
        self.assertIn('report.fadeLocalDegrees <= 0.5 and report.fadeLocalStuds <= 0.005', text)
        self.assertIn('report.fadeWorldDegrees <= 0.5 and report.fadeWorldStuds <= 0.005', text)
        self.assertIn('bump(report, "legacyFadeDelta", base[name]:Lerp(full[name], weight), bone.Transform)', text)
