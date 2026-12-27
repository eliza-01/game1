"""Registered animation layer authoring, owned by the existing Host Agent.

Studio Edit is the native compiler/verification worker.  The agent owns current
catalog provenance, durable create operations, deduplication and accepted
registry.  No runtime activation or source asset mutation in this service.
"""
from __future__ import annotations

import base64
import hashlib
import json
import math
import os
from pathlib import Path
import sys
import threading
import time
import uuid

from opencloud_assets import create_animation_asset, wait_for_operation, list_asset_versions
from mnpc_asset_naming import studio_template_parts
from animation_reimport_check import _version_id, _creator_matches
from services.native_layer_runtime import actor_runtime_rows, write_actor_runtime, player_runtime_rows, write_player_runtime

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/tools'))
from native_layer_trial import catalog_profiles, read_manifest, published_clip, source_carrier
from native_layer_batch import digest, is_current_publication

POLICY_VERSION = 'native-layer-authoring-v1'
PLAYER_POLICY = 'common-lower-v2-native-fade'
# Semantic format is independent of validation policy revisions. Keep the
# current key namespace so M695's accepted IDs are not invalidated.
PLAYER_CONTENT_FORMAT = 'common-lower-v2-native-fade'
# Explicit canonical authoring source for the current human rig families.
# Do not choose a random weapon or replace a missing common source silently.
COMMON_MOVEMENT = {'human_male': '1hs', 'human_female': '1hs'}
LEASE_SECONDS = 300


def _read(path, default):
    return json.loads(path.read_text(encoding='utf8')) if path.exists() else default


def _write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix('.tmp')
    with temp.open('w', encoding='utf8') as f:
        json.dump(data, f, indent=2, sort_keys=True, allow_nan=False)
        f.flush()
        os.fsync(f.fileno())
    temp.replace(path)


def _creator(credentials):
    return {key: str(credentials[key]) for key in ('creatorType', 'creatorId')}


def _source(profile):
    return profile['run']


def _profile_key(row):
    return (row['kind'], row['identity'], row['bindingId'], row['candidateKey'],
            row['locomotionSlot'], row['run']['clipId'], row['run']['assetId'])


def _report_key(row):
    return (row['kind'], row['identity'], row['bindingId'], row['candidateKey'],
            row['locomotionSlot'], row['attackClipId'], str(row['runId']))


def _expected_report_key(row):
    return (row['kind'], row['identity'], row['bindingId'], row['candidateKey'],
            row['locomotionSlot'], row['attack']['clipId'], row['run']['assetId'])


def _visual_provenance(kind, identity, visual):
    # A wrapper move/rename is not a different animation source. Retain the
    # pre-M778 digest namespace (actor key, not physical storage location).
    # The worker still receives and validates the real canonical path.
    if kind == 'character':
        return visual
    legacy = f'ServerStorage.{kind}s.{identity}.model.{identity}'
    canonical = 'ServerStorage.' + '.'.join(studio_template_parts(kind, identity))
    if visual.get('serverStoragePath') not in (legacy, canonical):
        raise ValueError('invalid native layer actor storage path: ' + identity)
    return dict(visual, serverStoragePath=legacy)


def _job_digest(group):
    if group['kind'] == 'character':
        return digest(group)
    profiles = [dict(p, visual=_visual_provenance(p['kind'], p['identity'], p['visual']))
                for p in group['profiles']]
    return digest(dict(group, profiles=profiles))


def plan_jobs(root=ROOT):
    """Source-scoped work, not attack x movement asset multiplication."""
    exclusions = []
    profiles = catalog_profiles(root, allow_incomplete=True, exclusions=exclusions, include_player_idle=True)
    rigs = {kind: {row['id' if kind == 'character' else 'slug']: row for row in
                   read_manifest(root, doc)['archetypes' if kind == 'character' else 'items']}
            for kind, doc in (('character', 'character-archetypes'), ('monster', 'monsters'), ('npc', 'npcs'))}
    equipment = read_manifest(root, 'npc-equipment')
    policies = ('system/tools/native_animation_layers/ClipCompiler.lua',
                'system/tools/native_animation_layers/StudioTrial.luau',
                'system/tools/native_animation_layers/StudioActorTrial.luau',
                'system/tools/native_animation_layers/StudioPublicationDraft.lua',
                'src/client/actor/ActorSkeletonMap.luau',
                'src/client/actor/ActorLowerBodyPose.luau')
    policy = digest([POLICY_VERSION] + [hashlib.sha256((root / p).read_bytes().replace(b'\r\n', b'\n')).hexdigest() for p in policies])
    # Select one explicitly designated movement source per character rig and slot.
    # The attack binding is only a consumer: its own weapon movement is not a
    # publication prerequisite. Preserve separate source provenance for it.
    common = {}
    manifest = read_manifest(root, 'character-animations')
    clips = {c['id']: c for c in manifest['clips']}
    for identity, rig in rigs['character'].items():
        for slot in ('run', 'walk', 'combat_idle'):
            rows = [b for b in manifest['bindings'] if b['characterId'] == identity and b['slot'] == slot]
            selected = [b for b in rows if b.get('scope') == 'base'] or [b for b in rows if b.get('scope') == 'weapon' and b.get('weaponSet') == COMMON_MOVEMENT.get(identity)]
            if len(selected) != 1 or not is_current_publication(manifest, selected[0]['clipId']):
                continue
            clip = published_clip(manifest, selected[0]['clipId'])
            source_row = clips[clip['clipId']]
            clip['revision'] = str(source_row['revision'])
            source_rig = rigs['character'].get(source_row['characterId'])
            if source_rig:
                common[(identity, slot)] = (clip, source_carrier(source_rig['skeleton']))
    groups = {}
    for original in profiles:
        profile = dict(original)
        if profile['kind'] == 'character':
            source = common.get((profile['identity'], profile['locomotionSlot']))
            if source:
                profile['weaponMovement'] = profile.get('run')
                profile.pop('coverageBlock', None)
                profile['run'], profile['runCarrier'] = source
            else:
                profile['coverageBlock'] = 'missing configured common movement source: ' + profile['locomotionSlot']
        if profile.get('coverageBlock'):
            exclusions.append({k: profile[k] for k in ('kind', 'identity', 'bindingId', 'locomotionSlot', 'coverageBlock')})
            continue
        player = profile['kind'] == 'character'
        rig = rigs[profile['kind']][profile['identity']]
        if player:
            visual = {'rigAssetId': str((rig.get('assembly') or {}).get('rig', {}).get('asset_id') or (rig.get('model') or {}).get('assetId') or ''),
                      'visualMode': rig.get('visualMode'), 'assembly': rig.get('assembly')}
        else:
            visual = {'modelAssetId': str(rig.get('model_asset_id') or ''), 'modelSha256': rig.get('model_published_sha256'),
                      'serverStoragePath': rig.get('server_storage_path')}
            if profile['kind'] == 'npc':
                visual['loadout'] = equipment.get('loadouts', {}).get(profile['identity'], {})
        # Bind verification to the real visual publication as well as skeleton.
        profile['visual'] = {k:v for k,v in visual.items() if k != 'assembly'}
        profile['visualFingerprint'] = digest(profile['visual'] if player else _visual_provenance(profile['kind'], profile['identity'], visual))
        source = _source(profile)
        identity = dict(kind=profile['kind'], identity=profile['identity'],
                        role='player_lower' if player else 'actor_lower',
                        skeletonSignature=profile['skeletonSignature'], source=source,
                        carrier=profile['runCarrier'])
        if player:
            identity['locomotionSlot'] = profile['locomotionSlot']
        key = digest(identity)
        group = groups.setdefault(key, dict(identity, sourceKey=key, profiles=[]))
        if any(p['bindingId'] == profile['bindingId'] and p['locomotionSlot'] == profile['locomotionSlot'] for p in group['profiles']):
            if player:
                # Weapon-specific movement variants do not multiply a common layer consumer.
                continue
            raise ValueError('ambiguous actor locomotion consumer: ' + profile['bindingId'])
        group['profiles'].append(profile)
    jobs = []
    for group in groups.values():
        group['profiles'].sort(key=_profile_key)
        group['policy'] = digest([policy, PLAYER_POLICY] + [hashlib.sha256((root / p).read_bytes().replace(b'\r\n', b'\n')).hexdigest() for p in ('system/studio-plugin/modules/StudioCommonLowerTrial.luau', 'src/shared/animation/PlayerBridgePose.luau')]) if group['role'] == 'player_lower' else policy
        group['jobId'] = _job_digest(group)
        parts = group['source']['clipId'].split('__')
        # Guard_02 may consume a Guard_01 source, but its distinct topology
        # must not publish under the same generated display name.
        if group['role'] == 'player_lower':
            group['name'] = group['identity'] + '__common__' + group['profiles'][0]['locomotionSlot'] + '__lower'
        else:
            parts[1] = group['identity']
            group['name'] = '__'.join(parts) + '__lower'
        jobs.append(group)
    jobs.sort(key=lambda job: (job['identity'] != 'human_male', job['kind'], job['identity'], job['source']['clipId']))
    return jobs, exclusions


def _bounded_number(value, low, high):
    return type(value) in (int, float) and math.isfinite(value) and low <= value <= high


def _metrics(row, fields):
    if not all(_bounded_number(row.get(key), 0, limit) for key, limit in fields.items()):
        raise ValueError('pose error exceeds budget or is missing')


def validate_reports(job, reports, published_id=None):
    if not isinstance(reports, list) or len(reports) != len(job['profiles']):
        raise ValueError('incomplete pair reports')
    expected = {_expected_report_key(p): p for p in job['profiles']}
    seen = set()
    for report in reports:
        key = _report_key(report)
        if key not in expected or key in seen:
            raise ValueError('unexpected or duplicate pair report')
        seen.add(key)
        if report.get('status') != 'LOCAL_PASS' or report.get('localChannelsPass') is not True:
            raise ValueError('pair local gate failed')
        if str(report.get('attackId')) != expected[key]['attack']['assetId']:
            raise ValueError('attack source differs')
        if published_id is not None and report.get('publishedLayerId') != published_id:
            raise ValueError('cloud asset not verified')
        if job['role'] == 'player_lower':
            if report.get('pairs') != 105 or report.get('curvePass') is not True:
                raise ValueError('common lower phase or bridge curve gate failed')
            _metrics(report, {**{k+'Degrees': .5 for k in ('lower','upper','local','world')},
                              **{k+'Studs': .005 for k in ('lower','upper','local','world')}, 'curveDegrees': .1})
            if report.get('fadeReference') != 'native-nlerp-bridge-lerp-v1':
                raise ValueError('native fade reference differs')
            if report.get('fadePairs') != 315 or str(report.get('fadeSourceId')) != (expected[key].get('weaponMovement') or expected[key]['run'])['assetId']:
                raise ValueError('weighted fade coverage differs')
            _metrics(report, {'fadeLocalDegrees': .5, 'fadeWorldDegrees': .5, 'fadeLocalStuds': .005, 'fadeWorldStuds': .005, 'baseCurveDegrees': .1})
            speed = report.get('speedTests', [])
            if len(speed) != 2 or any(r.get('pass') is not True for r in speed):
                raise ValueError('independent speed gate failed')
        else:
            _metrics(report, {'upperDegrees': .5, 'upperStuds': .005, 'untouchedDegrees': .5, 'untouchedStuds': .005})
            actor = report.get('actorParity') or {}
            if actor.get('pass') is not True or actor.get('curvePass') is not True or actor.get('samples') != (630 if published_id is not None else 54):
                raise ValueError('actor lower gate failed')
            _metrics(actor, {'curveDegrees': .1, 'localDegrees': .5, 'localStuds': .005,
                             'exactWorldDegrees': .5, 'exactWorldStuds': .005,
                             'worldDegrees': .5, 'worldStuds': .005})


def validate_artifact(job, meta, curve, reports):
    for key, value in {'kind': job['kind'], 'identity': job['identity'], 'role': job['role'],
                       'skeletonSignature': job['skeletonSignature'], 'sourceClipId': job['source']['clipId'],
                       'sourceAssetId': job['source']['assetId'], 'sourceSha256': job['source']['sha256'],
                       'sourceRevision': job['source']['revision']}.items():
        if meta.get(key) != value:
            raise ValueError('artifact provenance differs: ' + key)
    expected = sorted(digest(dict(bindingId=p['bindingId'], attack=p['attack'], locomotion=p['run'],
                                  slot=p['locomotionSlot'], candidateKey=p['candidateKey'])) for p in job['profiles'])
    if sorted(digest(c) for c in meta.get('consumers', [])) != expected:
        raise ValueError('artifact consumers differ')
    for name in ('mask', 'roots'):
        values = meta.get(name)
        if not isinstance(values, list) or not values or len(values) != len(set(values)) or not all(isinstance(v, str) and v for v in values):
            raise ValueError('invalid ' + name)
    if job['role'] == 'player_lower':
        profile = job['profiles'][0]
        if meta['mask'] != sorted(set(profile['parents']) - set(profile['upper'])) or meta['roots'] != [profile['bridge']]:
            raise ValueError('player lower topology differs')
        curves = curve.get('curves')
        base_curves = curve.get('baseCurves')
        bindings = {p['bindingId'] for p in job['profiles']}
        if curve.get('version') != 3 or not isinstance(curves, dict) or set(curves) != bindings or not isinstance(base_curves, dict) or set(base_curves) != bindings:
            raise ValueError('incomplete per-attack bridge curves')
        if not _bounded_number(meta.get('duration'), .000001, 20):
            raise ValueError('invalid lower duration')
        for report in reports:
            c = curves[report['bindingId']]
            if c.get('roots') != meta['roots'] or report.get('curveHz') != c.get('hz') or report.get('curveSamples') != c.get('intervals', -1)+1:
                raise ValueError('player curve report differs')
            if not _bounded_number(report.get('lowerDuration'), .000001, 20) or abs(report['lowerDuration'] - meta['duration']) > .001:
                raise ValueError('lower duration differs')
            if not _bounded_number(report.get('attackDuration'), .000001, 20) or not _bounded_number(c.get('duration'), .000001, 20) or abs(report['attackDuration'] - c['duration']) > .001:
                raise ValueError('attack curve duration differs')
            validate_curve(c, meta['roots'])
            base = base_curves[report['bindingId']]
            if report.get('baseCurveHz') != base.get('hz') or report.get('baseCurveSamples') != base.get('intervals', -1)+1:
                raise ValueError('base bridge curve report differs')
            if not _bounded_number(report.get('fadeDuration'), .000001, 20) or not _bounded_number(base.get('duration'), .000001, 20) or abs(report['fadeDuration'] - base['duration']) > .001:
                raise ValueError('fade source duration differs')
            validate_curve(base, meta['roots'])
        return
    n = curve.get('intervals')
    if (meta.get('intervals'), meta.get('duration'), meta.get('curveHz'), meta['roots']) != (n, curve.get('duration'), curve.get('hz'), curve.get('roots')):
        raise ValueError('curve metadata differs')
    for report in reports:
        actor = report['actorParity']
        if (actor.get('lowerBones'), actor.get('independentRoots')) != (len(meta['mask']), len(meta['roots'])):
            raise ValueError('actor topology evidence differs')
        if actor.get('curveHz') != curve.get('hz') or actor.get('curveSamples') != n + 1:
            raise ValueError('curve report differs')
    validate_curve(curve, meta['roots'])


def validate_curve(curve, roots):
    n = curve.get('intervals')
    if type(n) is not int or not 1 <= n <= 1200 or curve.get('version') != 1 or curve.get('phaseDomain') != 'normalized' or curve.get('rotation') != 'matrix3x3-row-major':
        raise ValueError('invalid curve contract')
    if not _bounded_number(curve.get('duration'), .000001, 20) or curve.get('hz') not in (60, 120, 240, 480):
        raise ValueError('invalid curve timing')
    if curve.get('roots') != roots:
        raise ValueError('curve root topology differs')
    samples = curve.get('samples')
    if not isinstance(samples, list) or len(samples) != n + 1:
        raise ValueError('incomplete curve')
    for sample in samples:
        if not isinstance(sample, list) or len(sample) != len(roots):
            raise ValueError('curve root count differs')
        for matrix in sample:
            if not isinstance(matrix, list) or len(matrix) != 9 or not all(_bounded_number(x, -1.001, 1.001) for x in matrix):
                raise ValueError('invalid rotation matrix')
            for i in range(3):
                for j in range(3):
                    dot = sum(matrix[i*3+k]*matrix[j*3+k] for k in range(3))
                    if abs(dot - (1 if i == j else 0)) > .002:
                        raise ValueError('nonorthogonal rotation matrix')
            det = (matrix[0]*(matrix[4]*matrix[8]-matrix[5]*matrix[7])
                   - matrix[1]*(matrix[3]*matrix[8]-matrix[5]*matrix[6])
                   + matrix[2]*(matrix[3]*matrix[7]-matrix[4]*matrix[6]))
            if abs(det - 1) > .002:
                raise ValueError('improper rotation matrix')


class NativeLayerCatalog:
    def __init__(self, root=ROOT, *, create=create_animation_asset, wait=wait_for_operation, planner=plan_jobs, versions=list_asset_versions):
        self.root = Path(root)
        self.local = self.root / '.control-center/native-layers'
        self.registry = self.root / 'assets/manifests/native-animation-layers.json'
        self.settings = self.local / 'settings.json'
        self.create, self.wait, self.planner, self.versions = create, wait, planner, versions
        self.lock = threading.RLock()
        self.lease = None
        self.worker_seen = float('-inf')
        self._plan_signature = None
        self._plan = None
        self._runtime_stamp = None

    def _plans(self, fresh=False):
        # Poll cheap stat stamps; re-plan from canonical manifests after a
        # publication, reimport, binding change or policy source change.
        files = [self.root / 'assets/manifests' / (n + '.json') for n in
                 ('character-archetypes', 'character-animations', 'monsters', 'monster-animations', 'npcs', 'npc-animations', 'npc-equipment')]
        files += list((self.root / 'system/tools/native_animation_layers').glob('*.*'))
        files += [self.root / p for p in ('system/studio-plugin/modules/StudioCommonLowerTrial.luau', 'src/shared/animation/PlayerBridgePose.luau')]
        files += [self.root / 'src/client/actor' / n for n in ('ActorSkeletonMap.luau', 'ActorLowerBodyPose.luau')]
        stamps = tuple((str(p), p.stat().st_mtime_ns, p.stat().st_size) for p in sorted(files) if p.exists())
        if fresh or self._plan is None or stamps != self._plan_signature:
            self._plan = self.planner(self.root)
            self._plan_signature = stamps
        return self._plan

    def _settings(self):
        value = _read(self.settings, {})
        return {'enabled': value.get('policy') == PLAYER_POLICY and value.get('enabled') is True}

    def _state(self, creator):
        return self.local / digest(creator) / 'failures.json'

    def _registry(self):
        return _read(self.registry, {'schemaVersion': 1, 'project': 'game1', 'migrationApproved': False, 'entries': {}})

    @staticmethod
    def _entry_key(creator, job):
        return digest([creator, job['jobId']])

    def _failures(self, creator):
        return _read(self._state(creator), {})

    def _expire(self):
        if self.lease and self.lease['expires'] < time.monotonic():
            self.lease = None

    def export_runtime(self, config):
        with self.lock:
            creator = _creator(config)
            jobs, _ = self._plans()
            stamp = (tuple(j['jobId'] for j in jobs), tuple(sorted(creator.items())),
                     self.registry.stat().st_mtime_ns if self.registry.exists() else None)
            targets = [self.root / 'src/shared/animation' / (name + '.luau') for name in ('NativeActorLowerRegistry', 'NativePlayerLowerRegistry')]
            if self._runtime_stamp == stamp and all(target.exists() for target in targets):
                return
            entries = self._registry()['entries']
            rows = actor_runtime_rows(jobs, entries, creator, self._entry_key)
            write_actor_runtime(self.root, rows)
            write_player_runtime(self.root, player_runtime_rows(jobs, entries, creator, self._entry_key))
            self._runtime_stamp = stamp

    def status(self, config):
        with self.lock:
            self._expire()
            self.export_runtime(config)
            jobs, excluded = self._plans()
            creator = _creator(config)
            entries = self._registry()['entries']
            failures = self._failures(creator)
            rows = []
            for job in jobs:
                entry = entries.get(self._entry_key(creator, job))
                error = failures.get(job['jobId'])
                current = self.lease and self.lease['jobId'] == job['jobId']
                stale = any(old.get('creator') == creator and old.get('meta', {}).get('identity') == job['identity']
                            and old.get('meta', {}).get('role') == job['role']
                            and old.get('source', {}).get('clipId') == job['source']['clipId']
                            for old in entries.values())
                status = 'READY' if entry else 'WORKING' if current else 'BLOCKED' if error else 'STALE' if stale else 'QUEUED'
                row = {k: job[k] for k in ('jobId', 'name', 'kind', 'identity', 'role', 'source')}
                row.update(status=status, pairs=len(job['profiles']))
                if entry:
                    row.update(assetId=entry['assetId'], curveHz=entry['curve'].get('hz'))
                if error:
                    row['error'] = error
                rows.append(row)
            return {'enabled': self._settings()['enabled'], 'configured': bool(config.get('configured')),
                    'workerOnline': time.monotonic() - self.worker_seen < 45 or self.lease is not None,
                    'rows': rows, 'excluded': excluded, 'migrationApproved': False}

    def configure(self, payload, config):
        with self.lock:
            if 'enabled' in payload:
                if type(payload['enabled']) is not bool:
                    raise ValueError('enabled must be boolean')
                if payload['enabled'] and not config.get('configured'):
                    raise ValueError('Open Cloud is not configured')
                _write(self.settings, {'enabled': payload['enabled'], 'policy': PLAYER_POLICY})
            if payload.get('retry') is True:
                # Never erase publication journals, including ambiguous create.
                _write(self._state(_creator(config)), {})
            return self.status(config)

    def claim(self, config):
        with self.lock:
            self.worker_seen = time.monotonic()
            self._expire()
            self.export_runtime(config)
            if not self._settings()['enabled'] or not config.get('configured') or self.lease:
                return {'job': None}
            creator = _creator(config)
            jobs, _ = self._plans()
            entries, failures = self._registry()['entries'], self._failures(creator)
            for job in jobs:
                if self._entry_key(creator, job) in entries or job['jobId'] in failures:
                    continue
                self.lease = {'jobId': job['jobId'], 'token': uuid.uuid4().hex,
                              'creator': creator, 'expires': time.monotonic() + LEASE_SECONDS}
                return {'job': job, 'lease': self.lease['token']}
            return {'job': None}

    def _leased(self, payload, config):
        self._expire()
        if not self.lease or payload.get('lease') != self.lease['token'] or payload.get('jobId') != self.lease['jobId'] or _creator(config) != self.lease['creator']:
            raise ValueError('expired or foreign layer job')
        self.lease['expires'] = time.monotonic() + LEASE_SECONDS
        self.worker_seen = time.monotonic()
        jobs, _ = self._plans(fresh=True)
        job = next((j for j in jobs if j['jobId'] == payload['jobId']), None)
        if job is None:
            raise ValueError('source catalog changed during authoring; stale candidate rejected')
        return job

    def release(self, payload, config):
        with self.lock:
            self._expire()
            if not self.lease or payload.get('lease') != self.lease['token'] or _creator(config) != self.lease['creator']:
                return {'released': False}
            if payload.get('error') and self._settings()['enabled']:
                failures = self._failures(self.lease['creator'])
                failures[self.lease['jobId']] = str(payload['error'])[:3000]
                _write(self._state(self.lease['creator']), failures)
            self.lease = None
            return {'released': True}

    def publish(self, payload, credentials):
        with self.lock:
            job = self._leased(payload, credentials)
            if not self._settings()['enabled']:
                raise ValueError('automatic layer publication paused')
            reports, meta, curve = payload['reports'], payload['meta'], payload['curve']
            validate_reports(job, reports)
            validate_artifact(job, meta, curve, reports)
            semantic = payload['semantic']
            if not isinstance(semantic, str) or not 2 < len(semantic) <= 5*1024*1024:
                raise ValueError('invalid sparse semantic fingerprint payload')
            # Semantic content, independent of serialization instance GUIDs or
            # source revision. Scope is one verified target skeleton/rig.
            semantics = json.loads(semantic)
            if not isinstance(semantics, list) or len(semantics) != 3 or not isinstance(semantics[2], list) or not semantics[2]:
                raise ValueError('invalid sparse semantic data')
            content = digest([PLAYER_CONTENT_FORMAT if job['role'] == 'player_lower' else POLICY_VERSION, job['role'], job['kind'], job['identity'], job['skeletonSignature'],
                              meta['mask'], meta['roots'], semantics])
            encoded = payload['rbxm']
            if not isinstance(encoded, str) or not 40 < len(encoded) <= 4*1024*1024:
                raise ValueError('invalid layer payload size')
            binary = base64.b64decode(encoded, validate=True)
            if len(binary) < 32 or not binary.startswith(b'<roblox!\x89\xff\r\n\x1a\n'):
                raise ValueError('expected native binary RBXM')
            creator = _creator(credentials)
            # Pin the first observed content for a source revision + policy.
            # A different retry payload may not create a second asset after
            # an ambiguous create, even if a partner's revision changed.
            pin = self.local / digest(creator) / 'source-pins' / (digest([job['sourceKey'], job['policy']]) + '.json')
            previous = _read(pin, None)
            if previous is not None and previous.get('contentKey') != content:
                raise ValueError('sparse content changed for the same source revision and policy; reconcile before retry')
            if previous is None:
                _write(pin, {'contentKey': content})
            folder = self.local / digest(creator) / 'content' / content
            folder.mkdir(parents=True, exist_ok=True)
            journal, clip = folder / 'publication.json', folder / 'layer.rbxm'
            state = _read(journal, None)
            if state:
                if state['creator'] != creator or state['contentKey'] != content or state['sha256'] != hashlib.sha256(clip.read_bytes()).hexdigest():
                    raise ValueError('content journal mismatch')
                if state['status'] == 'SUBMITTING':
                    raise ValueError('ambiguous create request; reconcile Roblox assets before retrying')
            else:
                registered = next((entry for entry in self._registry()['entries'].values()
                                   if entry.get('creator') == creator and entry.get('contentKey') == content
                                   and entry.get('status') == 'PUBLISHED_PARITY_PASS'), None)
                if registered:
                    # The canonical manifest survives local journal cleanup or
                    # workstation changes. Retain the original upload checksum,
                    # not the new RBXM serialization's internal GUIDs.
                    state = {'status': 'PUBLISHED_PENDING_VALIDATION', 'assetId': registered['assetId'],
                             'moderationState': 'Approved', 'revisionId': registered.get('publishedRevision'),
                             'publishedSha256': registered['publishedSha256'], 'adoptedRegistry': True}
                else:
                    state = {'status': 'SUBMITTING'}
                clip.write_bytes(binary)
                state.update(creator=creator, contentKey=content, sha256=hashlib.sha256(binary).hexdigest(), firstSource=job['source'])
                _write(journal, state)
                if not registered:
                    operation = self.create(clip, display_name=job['name'], description='game1 derived native animation layer',
                                            creator_type=creator['creatorType'], creator_id=creator['creatorId'], api_key=credentials['apiKey'])
                    state.update(status='OPERATION_PENDING', operationPath=operation)
                    _write(journal, state)
            if state['status'] == 'OPERATION_PENDING':
                try:
                    result = self.wait(state['operationPath'], api_key=credentials['apiKey'], timeout_seconds=15)
                except TimeoutError:
                    return {'status': 'OPERATION_PENDING'}
                state.update(status='PUBLISHED_PENDING_VALIDATION', assetId=str(result.asset_id),
                             revisionId=result.revision_id, moderationState=result.moderation_state)
                _write(journal, state)
            if state['status'] != 'PUBLISHED_PENDING_VALIDATION' or not str(state.get('assetId', '')).isdigit():
                raise ValueError('invalid cloud publication state')
            if state.get('moderationState') != 'Approved':
                # Only attest the submitted version; do not accept a later
                # manual overwrite as the validated layer.
                revision = str(state.get('revisionId') or '')
                approved = any(str(_version_id(row)) == revision and row.get('published') is True
                               and _creator_matches(row, creator['creatorType'], creator['creatorId'])
                               and (row.get('moderationResult') or {}).get('moderationState') == 'Approved'
                               for row in self.versions(state['assetId'], api_key=credentials['apiKey']))
                if not approved:
                    raise ValueError('derived asset moderation not approved; Retry blocked after Roblox approves')
                state['moderationState'] = 'Approved'
                _write(journal, state)
            self.lease.update(contentKey=content, assetId=state['assetId'], meta=meta)
            return {'status': state['status'], 'assetId': state['assetId'], 'contentKey': content,
                    'adoptedRegistry': bool(state.get('adoptedRegistry'))}

    def verify(self, payload, config):
        with self.lock:
            job = self._leased(payload, config)
            asset_id = self.lease.get('assetId')
            if not asset_id or payload.get('assetId') != asset_id:
                raise ValueError('no matching submitted layer')
            reports, meta, curve = payload['reports'], payload['meta'], payload['curve']
            validate_reports(job, reports, asset_id)
            validate_artifact(job, meta, curve, reports)
            if any(meta.get(k) != self.lease['meta'].get(k) for k in ('mask', 'roots', 'curveHz', 'intervals', 'duration')):
                raise ValueError('cloud layer topology or curve differs from submitted candidate')
            creator = _creator(config)
            content = self.lease['contentKey']
            state = _read(self.local / digest(creator) / 'content' / content / 'publication.json', {})
            if state.get('assetId') != asset_id or state.get('moderationState') != 'Approved':
                raise ValueError('cloud publication journal differs')
            registry = self._registry()
            registry['entries'][self._entry_key(creator, job)] = dict(
                jobId=job['jobId'], sourceKey=job['sourceKey'], policy=job['policy'], creator=creator,
                assetId=asset_id, contentKey=content, publishedSha256=state.get('publishedSha256', state['sha256']),
                publishedRevision=state.get('revisionId'),
                source=job['source'], meta=meta, curve=curve, reports=reports,
                status='PUBLISHED_PARITY_PASS', migrationApproved=False)
            _write(self.registry, registry)
            self.lease = None
            self.export_runtime(config)
            return {'status': 'PUBLISHED_PARITY_PASS', 'assetId': asset_id, 'migrationApproved': False}
