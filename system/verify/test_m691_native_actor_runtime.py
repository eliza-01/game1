"""Offline coverage of the M690 -> M691 current-registry projection."""
import copy
import json
import unittest
import test_m688_native_layer_catalog as catalog_tests

JOBS, CONFIG = catalog_tests.JOBS, catalog_tests.CONFIG


class NativeActorRuntimeProjection(unittest.TestCase):
    def test_current_verified_only(self):
        fixture = catalog_tests.NativeLayerCatalogTest('test_catalog_is_source_scoped_and_current')
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.jobs[:] = [copy.deepcopy(next(j for j in JOBS if j['role']=='actor_lower'))]
        service = fixture.service
        target = fixture.root / 'src/shared/animation/NativeActorLowerRegistry.luau'
        job, lease = fixture.claim()
        fixture.publish(job, lease)
        self.assertNotIn('987', target.read_text())
        fixture.verify(job, lease)
        def rows():
            return json.loads(target.read_text().split('[=[',1)[1].split(']=]',1)[0])
        key = '|'.join((job['kind'], job['identity'], job['source']['assetId']))
        self.assertEqual(set(rows()), {key})
        self.assertEqual(rows()[key]['assetId'], '987')
        self.assertEqual(rows()[key]['attacks'], sorted({p['attack']['clipId'] for p in job['profiles']}))
        self.assertEqual(rows()[key]['curve']['intervals'], 3)
        service.export_actor_runtime(dict(CONFIG, creatorId='456'))
        self.assertEqual(rows(), {})
        service.export_actor_runtime(CONFIG)
        self.assertEqual(set(rows()), {key})
        changed = copy.deepcopy(job)
        changed['jobId'] = 'a'*64
        fixture.jobs[:] = [changed]
        fixture.service = fixture.new_service()
        fixture.service.export_actor_runtime(CONFIG)
        self.assertEqual(rows(), {})
        fixture.create.assert_called_once()
