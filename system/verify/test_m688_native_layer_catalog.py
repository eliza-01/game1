"""M688: source-scoped planning, safe cloud journal, accepted registry, and gates.
No live Roblox calls in these tests; Studio acceptance remains mandatory.
"""
import base64
import copy
import hashlib
import json
from pathlib import Path
import sys
import shutil
import tempfile
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.native_layer_catalog import NativeLayerCatalog, plan_jobs, validate_reports, validate_artifact, digest
from opencloud_assets import UploadResult
from api.write_animations import route

JOBS, EXCLUDED = plan_jobs(ROOT)
CREATOR = {'creatorType': 'user', 'creatorId': '123'}
CONFIG = dict(CREATOR, configured=True)
CREDS = dict(CREATOR, apiKey='test')
RAW = b'<roblox!\x89\xff\r\n\x1a\n' + b'\x00'*32
IDENTITY = [1, 0, 0, 0, 1, 0, 0, 0, 1]


def payload_for(job, lease, asset_id=None):
    player = job['role'] == 'player_lower'
    mask = sorted(set(job['profiles'][0]['parents']) - set(job['profiles'][0]['upper'])) if player else ['Mesh/foot_l', 'Mesh/foot_r']
    roots = [job['profiles'][0]['bridge']] if player else mask
    curve = dict(version=1, phaseDomain='normalized', rotation='matrix3x3-row-major',
                 duration=.05, intervals=3, hz=60, roots=roots,
                 samples=[[IDENTITY[:] for _ in roots] for _ in range(4)])
    source = job['source']
    meta = dict(kind=job['kind'], identity=job['identity'], role=job['role'], skeletonSignature=job['skeletonSignature'],
                sourceClipId=source['clipId'], sourceAssetId=source['assetId'], sourceSha256=source['sha256'],
                sourceRevision=source['revision'], mask=mask, roots=roots, duration=.05, intervals=3, curveHz=60,
                consumers=[dict(bindingId=p['bindingId'], attack=p['attack'], locomotion=p['run'],
                                slot=p['locomotionSlot'], candidateKey=p['candidateKey']) for p in job['profiles']])
    reports = []
    for p in job['profiles']:
        row = {k:p[k] for k in ('kind','identity','bindingId','candidateKey','locomotionSlot')}
        row.update(attackClipId=p['attack']['clipId'], attackId=p['attack']['assetId'], runId=p['run']['assetId'],
                   status='LOCAL_PASS', localChannelsPass=True, upperDegrees=.03, upperStuds=0,
                   untouchedDegrees=.03, untouchedStuds=0, samplePairs=105 if asset_id and player else 9)
        if asset_id: row['publishedLayerId'] = asset_id
        if player:
            row.update(pairs=105, curvePass=True, curveDegrees=.03, curveHz=60, curveSamples=4,
                       lowerDuration=.05, attackDuration=.05, speedTests=[{'pass': True}, {'pass': True}],
                       fadeReference='native-nlerp-bridge-lerp-v1', fadePairs=315, fadeSourceId=(p.get('weaponMovement') or p['run'])['assetId'], fadeDuration=.05,
                       fadeLocalDegrees=.03, fadeWorldDegrees=.03, fadeLocalStuds=0, fadeWorldStuds=0,
                       baseCurveDegrees=.03, baseCurveSamples=4, baseCurveHz=60,
                       **{k+'Degrees': .03 for k in ('lower','local','world')},
                       **{k+'Studs': 0 for k in ('lower','local','world')})
        else:
            row['actorParity'] = dict(curvePass=True, samples=630 if asset_id else 54, curveDegrees=.03,
                                      localDegrees=.03, localStuds=0, exactWorldDegrees=.03, exactWorldStuds=0,
                                      worldDegrees=.03, worldStuds=0, curveHz=60, curveSamples=4,
                                      lowerBones=len(mask), independentRoots=len(roots), **{'pass': True})
        reports.append(row)
    if player:
        curve = dict(version=3, curves={p['bindingId']:copy.deepcopy(curve) for p in job['profiles']},
                     baseCurves={p['bindingId']:copy.deepcopy(curve) for p in job['profiles']})
    return dict(jobId=job['jobId'], lease=lease, meta=meta, curve=curve, reports=reports,
                semantic=json.dumps(['Action3', False, [[0,'Keyframe',[]],[.05,'Keyframe',[]]]]),
                rbxm=base64.b64encode(RAW).decode(), assetId=asset_id)


class NativeLayerCatalogTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.job = copy.deepcopy(next(j for j in JOBS if j['identity']=='human_female' and 'run' in j['name']))
        self.jobs = [self.job]
        self.create = Mock(return_value='operations/1')
        self.wait = Mock(return_value=UploadResult('operations/1', '987', '1', 'Approved'))
        self.service = self.new_service()

    def new_service(self):
        return NativeLayerCatalog(self.root, planner=lambda _: (copy.deepcopy(self.jobs), []),
                                  create=self.create, wait=self.wait, versions=Mock(return_value=[]))

    def claim(self):
        self.service.configure({'enabled': True}, CONFIG)
        claim = self.service.claim(CONFIG)
        return claim['job'], claim['lease']

    def publish(self, job, lease):
        return self.service.publish(payload_for(job, lease), CREDS)

    def verify(self, job, lease, asset_id='987'):
        return self.service.verify(payload_for(job, lease, asset_id), CONFIG)

    def test_catalog_is_source_scoped_and_current(self):
        self.assertEqual(sum(j['role']=='player_lower' for j in JOBS), 6)
        # Actor registrations evolve independently of the common-player jobs.
        # Validate source grouping below, and require explicit coverage for
        # unsupported or unpublished bindings, rather than a historical count.
        self.assertTrue(any(j['role']=='actor_lower' for j in JOBS))
        self.assertTrue(all(r.get('reason') or r.get('coverageBlock') for r in EXCLUDED))
        self.assertEqual(len({j['name'] for j in JOBS}), len(JOBS))
        for j in JOBS:
            for p in j['profiles']:
                self.assertEqual(j['source'], p['run'])
                self.assertIn('revision', p['run'])
        warsmith = [j for j in JOBS if j['identity']=='warsmith']
        self.assertEqual([len(j['profiles']) for j in warsmith], [2,2])

    def test_outfit_change_keeps_player_identity_and_mismatch_is_isolated(self):
        files=['assets/manifests/'+n+'.json' for n in ('character-archetypes','character-animations','monsters','monster-animations','npcs','npc-animations','npc-equipment')]
        files += ['system/tools/native_animation_layers/'+n for n in ('ClipCompiler.lua','StudioTrial.luau','StudioActorTrial.luau','StudioPublicationDraft.lua')]
        files += ['src/client/actor/ActorSkeletonMap.luau','src/client/actor/ActorLowerBodyPose.luau','system/studio-plugin/modules/StudioCommonLowerTrial.luau','src/shared/animation/PlayerBridgePose.luau']
        for name in files:
            target=self.root/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(ROOT/name,target)
        before,_=plan_jobs(self.root)
        path=self.root/'assets/manifests/character-archetypes.json';data=json.loads(path.read_text(encoding='utf8'))
        male=next(r for r in data['archetypes'] if r['id']=='human_male')
        male['assembly']['fingerprint']='changed-outfit';male['assembly']['parts']={}
        path.write_text(json.dumps(data),encoding='utf8')
        after,_=plan_jobs(self.root)
        self.assertEqual([j['jobId'] for j in before],[j['jobId'] for j in after])
        male['skeleton']['signature']='incompatible';path.write_text(json.dumps(data),encoding='utf8')
        after,excluded=plan_jobs(self.root)
        self.assertFalse(any(j['identity']=='human_male' for j in after))
        self.assertEqual([j['jobId'] for j in before if j['identity']!='human_male'],[j['jobId'] for j in after])
        self.assertTrue(any(r.get('reason')=='SKELETON_PROFILE_MISMATCH' and r['identity']=='human_male' for r in excluded))

    def test_verified_player_reuse_requires_identical_rig_and_contract(self):
        from services.native_layer_reuse import reuse_verified_player_entries
        current=copy.deepcopy(self.job)
        old=copy.deepcopy(current);old['jobId']='old-job';old['sourceKey']='old-source';old['skeletonSignature']='old-signature'
        for p in old['profiles']:
            p['skeletonSignature']='old-signature';p['visualFingerprint']='old-outfit';p['candidateKey']='old-'+p['candidateKey']
        data=payload_for(old,'lease','987')
        previous=dict(jobId=old['jobId'],sourceKey=old['sourceKey'],policy=old['policy'],source=old['source'],creator=CREATOR,
                      assetId='987',status='PUBLISHED_PARITY_PASS',meta=data['meta'],curve=data['curve'],reports=data['reports'])
        key=NativeLayerCatalog._entry_key(CREATOR,old)
        registry={'entries':{key:previous}}
        bad=copy.deepcopy(current);bad['profiles'][0]['visual']['rigAssetId']='999999'
        self.assertEqual(reuse_verified_player_entries(registry,[old],[bad]),[])
        self.assertEqual(reuse_verified_player_entries(registry,[old],[current]),[(current['identity'],current['locomotionSlot'],'987')])
        migrated=registry['entries'][NativeLayerCatalog._entry_key(CREATOR,current)]
        self.assertEqual(migrated['curve'],previous['curve'])
        self.assertEqual(migrated['reuseProvenance']['oldEntryKey'],key)
        self.assertEqual(registry['entries'][key],previous)
        self.assertEqual(reuse_verified_player_entries(registry,[old],[current]),[])

    def test_disabled_and_single_lease(self):
        self.assertIsNone(self.service.claim(CONFIG)['job'])
        job, lease = self.claim()
        self.assertEqual(job['jobId'], self.job['jobId'])
        self.assertIsNone(self.service.claim(CONFIG)['job'])
        with self.assertRaisesRegex(ValueError, 'foreign'):
            self.publish(job, 'wrong')
        self.create.assert_not_called()
        self.service.release({'lease':lease}, CONFIG)
        self.assertIsNotNone(self.service.claim(CONFIG)['job'])

    def test_verified_registry_is_atomic_gate_and_not_runtime(self):
        job, lease = self.claim()
        result = self.publish(job, lease)
        self.assertEqual(result['assetId'], '987')
        self.assertFalse(self.service.registry.exists())
        self.assertEqual(self.service.status(CONFIG)['rows'][0]['status'], 'WORKING')
        self.assertEqual(self.verify(job, lease)['status'], 'PUBLISHED_PARITY_PASS')
        registry = json.loads(self.service.registry.read_text())
        entry = next(iter(registry['entries'].values()))
        self.assertEqual(entry['assetId'], '987')
        self.assertEqual(entry['source'], job['source'])
        self.assertFalse(registry['migrationApproved'])
        self.assertIsNone(self.service.claim(CONFIG)['job'])
        self.assertEqual(self.new_service().status(CONFIG)['rows'][0]['status'], 'READY')
        self.create.assert_called_once()

    def test_attack_change_revalidates_without_republishing_same_lower(self):
        job, lease = self.claim()
        self.publish(job, lease)
        self.verify(job, lease)
        changed = copy.deepcopy(job)
        changed['profiles'][0]['attack']['revision'] = '999'
        changed['profiles'][0]['attack']['sha256'] = 'a'*64
        changed['jobId'] = digest(changed)
        self.jobs[:] = [changed]
        self.service = self.new_service()
        self.assertEqual(self.service.status(CONFIG)['rows'][0]['status'], 'STALE')
        job, lease = self.claim()
        self.assertEqual(self.publish(job, lease)['assetId'], '987')
        self.verify(job, lease)
        self.create.assert_called_once()
        self.assertEqual(len(json.loads(self.service.registry.read_text())['entries']), 2)

    def test_canonical_manifest_can_reuse_id_without_local_content_journal(self):
        job, lease = self.claim()
        self.publish(job, lease)
        self.verify(job, lease)
        shutil.rmtree(self.service.local)
        changed = copy.deepcopy(job)
        changed['profiles'][0]['attack']['revision'] = '999'
        changed['jobId'] = digest(changed)
        self.jobs[:] = [changed]
        self.service = self.new_service()
        job, lease = self.claim()
        self.assertEqual(self.publish(job, lease)['assetId'], '987')
        self.verify(job, lease)
        self.create.assert_called_once()

    def test_repeated_request_and_pending_operation_resume(self):
        job, lease = self.claim()
        self.wait.side_effect = TimeoutError('pending')
        self.assertEqual(self.publish(job, lease)['status'], 'OPERATION_PENDING')
        self.service.release({'lease':lease}, CONFIG)
        self.service = self.new_service()
        self.wait.side_effect = None
        job, lease = self.claim()
        self.assertEqual(self.publish(job, lease)['assetId'], '987')
        self.create.assert_called_once()
        self.assertEqual(self.wait.call_args.args[0], 'operations/1')

    def test_ambiguous_create_and_changed_payload_are_blocked(self):
        job, lease = self.claim()
        self.create.side_effect = OSError('network unknown')
        with self.assertRaises(OSError): self.publish(job, lease)
        self.service.release({'lease':lease,'error':'network unknown'}, CONFIG)
        self.assertEqual(self.service.status(CONFIG)['rows'][0]['status'], 'BLOCKED')
        self.assertIsNone(self.service.claim(CONFIG)['job'])
        self.service.configure({'retry':True}, CONFIG)
        job, lease = self.claim()
        with self.assertRaisesRegex(ValueError, 'ambiguous create'): self.publish(job, lease)
        p = payload_for(job, lease)
        p['semantic'] = json.dumps(['Action2',False,[[0,'changed',[]]]])
        with self.assertRaisesRegex(ValueError, 'sparse content changed'): self.service.publish(p, CREDS)
        self.create.assert_called_once()

    def test_catalog_mutation_during_lease_rejected_before_create(self):
        job, lease = self.claim()
        self.jobs[0]['jobId'] = 'changed'
        with self.assertRaisesRegex(ValueError,'stale candidate'): self.publish(job, lease)
        self.create.assert_not_called()

    def test_invalid_native_report_or_curve_never_uploaded(self):
        job, lease = self.claim()
        p = payload_for(job, lease)
        p['reports'][0]['curvePass'] = False
        with self.assertRaisesRegex(ValueError,'bridge curve gate'): self.service.publish(p, CREDS)
        p = payload_for(job, lease)
        next(iter(p['curve']['curves'].values()))['samples'][0][0] = [0]*9
        with self.assertRaisesRegex(ValueError,'nonorthogonal'): self.service.publish(p, CREDS)
        self.create.assert_not_called()

    def test_cloud_report_and_wrong_asset_gate(self):
        job, lease = self.claim()
        self.publish(job, lease)
        p = payload_for(job, lease, '987')
        p['reports'][0]['publishedLayerId'] = 'fake'
        with self.assertRaisesRegex(ValueError,'cloud asset not verified'): self.service.verify(p, CONFIG)
        p = payload_for(job, lease, '987')
        p['reports'][0]['pairs'] = 9
        with self.assertRaisesRegex(ValueError,'phase or bridge curve gate'): self.service.verify(p, CONFIG)
        self.assertFalse(self.service.registry.exists())

    def test_actor_published_lower_requires_630_samples(self):
        self.jobs[:] = [copy.deepcopy(next(j for j in JOBS if j['role']=='actor_lower'))]
        job, lease = self.claim()
        self.publish(job, lease)
        p = payload_for(job, lease, '987')
        p['reports'][0]['actorParity']['samples'] = 54
        with self.assertRaisesRegex(ValueError,'actor lower gate'): self.service.verify(p, CONFIG)
        self.verify(job, lease)
        self.create.assert_called_once()

    def test_old_automatic_upper_settings_do_not_enable_new_policy(self):
        self.service.settings.parent.mkdir(parents=True)
        self.service.settings.write_text(json.dumps({'enabled':True}))
        self.assertFalse(self.service.status(CONFIG)['enabled'])
        self.assertIsNone(self.service.claim(CONFIG)['job'])
        self.create.assert_not_called()

    def test_missing_attack_curve_or_speed_gate_blocks_publication(self):
        job, lease = self.claim()
        p = payload_for(job, lease)
        p['curve']['curves'].pop(next(iter(p['curve']['curves'])))
        with self.assertRaisesRegex(ValueError, 'incomplete per-attack'): self.service.publish(p, CREDS)
        p = payload_for(job, lease)
        p['reports'][0]['speedTests'][0]['pass'] = False
        with self.assertRaisesRegex(ValueError, 'speed gate'): self.service.publish(p, CREDS)
        self.create.assert_not_called()

    def test_route_and_retired_pilot(self):
        deps = {'native_layers':self.service,'publication_config':lambda:CONFIG,'publication_credentials':lambda:CREDS}
        status, data = route('/api/animations/native-layers/settings', lambda:{'enabled':True}, deps)
        self.assertEqual(status,200)
        self.assertTrue(data['enabled'])
        self.assertEqual(route('/api/animations/native-layer-pilot',lambda:{},deps)[0],410)

    def test_studio_worker_reads_live_plan_and_actual_cloud_lower(self):
        adapter = (ROOT/'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        actor = (ROOT/'system/tools/native_animation_layers/StudioActorTrial.luau').read_text()
        self.assertIn('request, "claim"', adapter)
        self.assertIn('SerializeInstancesAsync({clip})', adapter)
        self.assertIn('request("verify", verified)', adapter)
        self.assertNotIn('Prepare Layers', adapter)
        self.assertNotIn('Layer Pilot', adapter)
        self.assertIn('ctx.profile.publishedLayerId', actor)
        self.assertLess(actor.index('ctx.sample({}, 0, 0)'), actor.index('ResolveLowerBodyPaths(visual)'))

if __name__ == '__main__': unittest.main()
