"""Project verified actor and player layers into the existing Rojo source tree.

Only current job IDs belonging to the configured creator may enter Runtime.
No publication or source modification takes place here.
"""
import hashlib
import json


def actor_runtime_rows(jobs, entries, creator, entry_key):
    rows = {}
    for job in jobs:
        if job['role'] != 'actor_lower':
            continue
        entry = entries.get(entry_key(creator, job))
        if not entry or entry.get('status') != 'PUBLISHED_PARITY_PASS':
            continue
        if any(entry.get(k) != job[k] for k in ('jobId', 'sourceKey', 'policy', 'source')) or entry.get('creator') != creator:
            continue
        meta, curve = entry['meta'], entry['curve']
        asset = str(entry['assetId'])
        if not asset.isdigit() or int(asset) <= 0:
            continue
        key = '|'.join((job['kind'], job['identity'], job['source']['assetId']))
        row = dict(assetId=asset, mask=meta['mask'], curve=curve,
                   attacks=sorted({profile['attack']['clipId'] for profile in job['profiles']}))
        if key in rows and rows[key] != row:
            raise ValueError('ambiguous actor runtime layer: ' + key)
        rows[key] = row
    return rows


def player_runtime_rows(jobs, entries, creator, entry_key):
    # Full/partial pose acceptance is a catalog property, not permission to
    # activate the player path. Intern repeated curves rather than multiplying
    # the same attack curve by Run/Walk/Idle or weapon consumers.
    layers, curves = {}, {}

    def intern(curve):
        key = hashlib.sha256(json.dumps(curve, sort_keys=True, separators=(',', ':'), allow_nan=False).encode()).hexdigest()
        curves.setdefault(key, curve)
        return key

    for job in jobs:
        if job['role'] != 'player_lower':
            continue
        entry = entries.get(entry_key(creator, job))
        if not entry or entry.get('status') != 'PUBLISHED_PARITY_PASS':
            continue
        if any(entry.get(k) != job[k] for k in ('jobId', 'sourceKey', 'policy', 'source')) or entry.get('creator') != creator:
            continue
        meta, curve = entry['meta'], entry['curve']
        asset = str(entry['assetId'])
        if not asset.isdigit() or int(asset) <= 0 or curve.get('version') != 3:
            continue
        key = '|'.join((job['identity'], job['locomotionSlot']))
        row = dict(assetId=asset, sourceAssetId=job['source']['assetId'],
                   skeletonSignature=job['skeletonSignature'], mask=meta['mask'], bridge=meta['roots'][0],
                   duration=meta['duration'], consumers={})
        for profile in job['profiles']:
            attack = profile['attack']
            base = profile.get('weaponMovement') or profile['run']
            consumer_key = '|'.join((attack['clipId'], attack['assetId'], base['assetId']))
            binding = profile['bindingId']
            consumer = dict(attackCurve=intern(curve['curves'][binding]), baseCurve=intern(curve['baseCurves'][binding]),
                            attackAssetId=attack['assetId'], baseAssetId=base['assetId'])
            if consumer_key in row['consumers'] and row['consumers'][consumer_key] != consumer:
                raise ValueError('ambiguous player runtime consumer: ' + consumer_key)
            row['consumers'][consumer_key] = consumer
        if key in layers and layers[key] != row:
            raise ValueError('ambiguous player runtime layer: ' + key)
        layers[key] = row
    return dict(layers=layers, curves=curves)


def write_actor_runtime(root, rows):
    _write_runtime(root, 'NativeActorLowerRegistry', rows)


def write_player_runtime(root, rows):
    _write_runtime(root, 'NativePlayerLowerRegistry', rows)


def _write_runtime(root, name, rows):
    path = root / 'src/shared/animation' / (name + '.luau')
    payload = json.dumps(rows, sort_keys=True, separators=(',', ':'), allow_nan=False)
    # JSON only contains trusted numeric/path data, but select a safe long-string delimiter.
    eq = '='
    while ']' + eq + ']' in payload:
        eq += '='
    text = ('-- Generated from current cloud-verified Native Layers. Do not edit.\n'
            'local HttpService = game:GetService("HttpService")\n'
            'return table.freeze(HttpService:JSONDecode([' + eq + '[' + payload + ']' + eq + ']))\n')
    if path.exists() and path.read_text(encoding='utf8') == text:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix('.tmp')
    temp.write_text(text, encoding='utf8')
    temp.replace(path)
