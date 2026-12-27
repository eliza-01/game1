"""Migrate verified player-layer identities after removing outfit provenance.

Only identical published rig assets and complete, identical animation contracts
may reuse a prior accepted result. This never publishes or reruns parity tests.
"""
from copy import deepcopy
from services.native_layer_catalog import NativeLayerCatalog, validate_artifact, validate_reports
from native_layer_batch import digest


def _contract(job):
    if job['role'] != 'player_lower' or job['kind'] != 'character' or not job['profiles']:
        raise ValueError('not a player lower job')
    profiles = []
    for profile in job['profiles']:
        visual = profile['visual']
        asset = str(visual.get('rigAssetId') or '')
        if visual.get('visualMode') != 'assembly' or not asset.isdigit() or int(asset) <= 0:
            raise ValueError('missing published assembly rig')
        profiles.append({k: v for k, v in profile.items() if k not in ('candidateKey', 'skeletonSignature', 'visualFingerprint')})
    return dict({k: v for k, v in job.items() if k not in ('jobId', 'sourceKey', 'skeletonSignature', 'profiles')},
                profiles=sorted(profiles, key=lambda p: p['bindingId']))


def reuse_verified_player_entries(registry, previous_jobs, current_jobs):
    new_by_slot = {(j['identity'], j['locomotionSlot']):j for j in current_jobs if j['role']=='player_lower'}
    entries = registry['entries']
    reused = []
    for old in previous_jobs:
        new = new_by_slot.get((old['identity'], old['locomotionSlot']))
        if not new or old['jobId'] == new['jobId']:
            continue
        try:
            contract = _contract(old)
            if contract != _contract(new):
                continue
        except ValueError:
            continue
        for key, entry in list(entries.items()):
            if entry.get('jobId') != old['jobId'] or entry.get('status') != 'PUBLISHED_PARITY_PASS':
                continue
            creator = entry['creator']
            if key != NativeLayerCatalog._entry_key(creator, old) or any(entry.get(k) != old[k] for k in ('jobId','sourceKey','policy','source')):
                continue
            target = NativeLayerCatalog._entry_key(creator, new)
            if target in entries:
                continue
            validate_reports(old, entry['reports'], entry['assetId'])
            validate_artifact(old, entry['meta'], entry['curve'], entry['reports'])
            moved = deepcopy(entry)
            moved.update(jobId=new['jobId'], sourceKey=new['sourceKey'])
            moved['meta']['skeletonSignature'] = new['skeletonSignature']
            candidates = {p['bindingId']:p['candidateKey'] for p in new['profiles']}
            for row in moved['meta']['consumers'] + moved['reports']:
                row['candidateKey'] = candidates[row['bindingId']]
            moved['reuseProvenance'] = dict(reason='same_published_rig_and_animation_contract', oldEntryKey=key,
                oldJobId=old['jobId'], oldSkeletonSignature=old['skeletonSignature'],
                rigAssetId=old['profiles'][0]['visual']['rigAssetId'], contractSha256=digest(contract))
            validate_reports(new, moved['reports'], moved['assetId'])
            validate_artifact(new, moved['meta'], moved['curve'], moved['reports'])
            entries[target] = moved
            reused.append((new['identity'], new['locomotionSlot'], moved['assetId']))
    return reused
