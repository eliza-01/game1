"""M694 failure isolation: no weakened gate or old-worker leases."""
import copy
import unittest
import test_m688_native_layer_catalog as fixtures
from api.write_animations import route, NATIVE_LAYER_WORKER_PROTOCOL
from services.native_layer_catalog import validate_reports


class FadeDiagnostic(unittest.TestCase):
    def test_claim_requires_current_protocol_before_leasing(self):
        fixture = fixtures.NativeLayerCatalogTest('test_catalog_is_source_scoped_and_current')
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.service.configure({'enabled': True}, fixtures.CONFIG)
        deps = {'native_layers': fixture.service, 'publication_config': lambda: fixtures.CONFIG}
        for body in ({}, {'workerProtocol': 1}, {'workerProtocol': 2}, {'workerProtocol': '2'}, {'workerProtocol': 2.0}, None):
            status, response = route('/api/animations/native-layers/claim', lambda: body, deps)
            self.assertEqual(status, 409)
            self.assertIn('protocol mismatch', response['error'])
            self.assertIsNone(fixture.service.lease)
        status, response = route('/api/animations/native-layers/claim', lambda: {'workerProtocol': NATIVE_LAYER_WORKER_PROTOCOL}, deps)
        self.assertEqual(status, 200)
        self.assertIsNotNone(response['job'])
        self.assertIsNotNone(fixture.service.lease)
        fixture.create.assert_not_called()

    def test_failure_evidence_does_not_replace_pose_gate(self):
        job = next(j for j in fixtures.JOBS if j['role'] == 'player_lower')
        payload = fixtures.payload_for(job, 'lease')
        for metric, value in [('fadeLocalDegrees', .501), ('fadeWorldStuds', .00501), ('baseCurveDegrees', .101)]:
            reports = copy.deepcopy(payload['reports'])
            reports[0][metric] = value
            reports[0]['fadeDiagnostics'] = [{'region': 'upper', 'isolatedVsNlerpDegrees': 0}]
            with self.assertRaises(ValueError):
                validate_reports(job, reports)
        validate_reports(job, payload['reports'])

    def test_diagnostic_probes_do_not_accept_or_publish_failed_pose(self):
        trial = (fixtures.ROOT / 'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text()
        worker = (fixtures.ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        for marker in ('rawVsCommon', 'rawVsIsolated', 'isolatedVsLegacy', 'isolatedVsNlerp', 'isolatedVsSlerp', 'exactBridge'):
            self.assertIn(marker, trial)
        self.assertIn('if not pass then', trial)
        self.assertIn('if pass and accept then', trial)
        self.assertIn('FADE_GATE', worker)
        self.assertIn('FADE_PROBE', worker)
        self.assertIn('workerProtocol = WORKER_PROTOCOL', worker)
        self.assertIn('local WORKER_PROTOCOL = 3', worker)
