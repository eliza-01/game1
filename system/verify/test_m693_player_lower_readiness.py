"""M693: common combat-idle, weighted pose evidence, current runtime data."""
import copy
import json
from pathlib import Path
import unittest
import test_m688_native_layer_catalog as fixtures
from services.native_layer_catalog import validate_reports, validate_artifact

ROOT = Path(__file__).resolve().parents[2]

class PlayerLowerReadiness(unittest.TestCase):
    def test_idle_only_two_assets_not_per_weapon(self):
        jobs = fixtures.JOBS
        idle = [j for j in jobs if j['role']=='player_lower' and j['locomotionSlot']=='combat_idle']
        self.assertEqual(len(idle), 2)
        self.assertEqual({j['identity'] for j in idle}, {'human_male', 'human_female'})
        self.assertEqual({j['source']['assetId'] for j in idle}, {'133422596292935', '76353644425278'})
        self.assertEqual(sum(len(j['profiles']) for j in idle), 12)
        for j in idle:
            for p in j['profiles']:
                self.assertEqual(j['source'], p['run'])
        self.assertTrue(any(p.get('weaponMovement') and p['weaponMovement']['assetId'] != j['source']['assetId'] for j in idle for p in j['profiles']))

    def test_partial_weight_and_fade_source_gate(self):
        job = next(j for j in fixtures.JOBS if j['role']=='player_lower')
        payload = fixtures.payload_for(job, 'lease')
        validate_reports(job, payload['reports'])
        validate_artifact(job, payload['meta'], payload['curve'], payload['reports'])
        for key, value in [('fadePairs', 314), ('fadeSourceId', '9'), ('fadeWorldDegrees', .51), ('baseCurveDegrees', .11)]:
            reports = copy.deepcopy(payload['reports'])
            reports[0][key] = value
            with self.assertRaises(ValueError):
                validate_reports(job, reports)
        bad = copy.deepcopy(payload['curve'])
        bad['baseCurves'].pop(next(iter(bad['baseCurves'])))
        with self.assertRaises(ValueError):
            validate_artifact(job, payload['meta'], bad, payload['reports'])

    def test_only_current_verified_player_data_exported_and_interned(self):
        fixture = fixtures.NativeLayerCatalogTest('test_catalog_is_source_scoped_and_current')
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.jobs[:] = [copy.deepcopy(next(j for j in fixtures.JOBS if j['role']=='player_lower'))]
        job, lease = fixture.claim()
        target = fixture.root / 'src/shared/animation/NativePlayerLowerRegistry.luau'
        def rows():
            return json.loads(target.read_text().split('[=[',1)[1].split(']=]',1)[0])
        fixture.publish(job, lease)
        self.assertEqual(rows(), {'layers': {}, 'curves': {}})
        fixture.verify(job, lease)
        data = rows()
        self.assertEqual(len(data['curves']), 1)  # all fixture curves identical
        layer = data['layers'][job['identity']+'|'+job['locomotionSlot']]
        self.assertEqual(layer['assetId'], '987')
        self.assertEqual(len(layer['consumers']), len(job['profiles']))
        self.assertEqual(layer['sourceAssetId'], job['source']['assetId'])
        fixture.service.export_runtime(dict(fixtures.CONFIG, creatorId='456'))
        self.assertEqual(rows(), {'layers': {}, 'curves': {}})
        fixture.service.export_runtime(fixtures.CONFIG)
        self.assertEqual(rows(), data)
        fixture.jobs[0]['jobId'] = 'a'*64
        fixture.service = fixture.new_service()
        fixture.service.export_runtime(fixtures.CONFIG)
        self.assertEqual(rows(), {'layers': {}, 'curves': {}})

    def test_shared_runtime_bridge_and_native_weight_tests(self):
        trial = (ROOT/'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text()
        for marker in ('profile.locomotionSlot == "combat_idle"', 'profile.weaponMovement or profile.run',
                       '{0.25, 0.5, 0.75}', 'sample({fadeBase, "attack", "lower"}',
                       'BridgePose.Apply(bridge, host, interpolate(attackPhase)', 'report.fadePairs == 315'):
            self.assertIn(marker, trial)
        config = json.loads((ROOT/'system/studio-plugin/plugin.project.json').read_text())
        path = ROOT/'system/studio-plugin'/config['tree']['modules']['PlayerBridgePose']['$path']
        self.assertEqual(path.resolve(), (ROOT/'src/shared/animation/PlayerBridgePose.luau').resolve())
