"""One editable run timeline per verified player Lower source.

Only current, published movement consumers of NativePlayerLowerRegistry are
alias candidates. Lower parity is verified in combat; ordinary full-body
consumer foot-contact phase still requires Studio acceptance. Unknown/new
clips remain independently editable; never infer membership from weapon name.
"""
import json
from pathlib import Path


IDENTITY_FIELDS = ('animationAssetId', 'animationRevision', 'animationSourceHash')


def current(binding, row):
    return all(binding.get(k) == row[k] for k in IDENTITY_FIELDS)


def annotate(root, rows):
    path = Path(root) / 'src/shared/animation/NativePlayerLowerRegistry.luau'
    if not path.exists():
        return
    # This file is the existing generated Runtime contract, not a second registry.
    raw = path.read_text(encoding='utf-8')
    payload = raw.split('JSONDecode([=[', 1)
    if len(payload) != 2 or ']=]' not in payload[1]:
        raise ValueError('Invalid native player lower registry')
    registry = json.loads(payload[1].split(']=]', 1)[0])
    for key, layer in registry['layers'].items():
        identity, slot = key.rsplit('|', 1)
        if slot != 'run':
            continue
        owner = 'character__' + identity
        candidates = [r for r in rows.values() if r.get('owner') == owner and r['subjectType'] == 'characters'
                      and r['slot'] == 'run' and r['looped'] and r['animationAssetId'].isdigit()
                      and int(r['animationAssetId']) > 0]
        canonical = [r for r in candidates if r['animationAssetId'] == layer['sourceAssetId']]
        if len(canonical) != 1:
            continue
        source = canonical[0]
        verified = {layer['sourceAssetId']}
        verified.update(c['baseAssetId'] for c in layer['consumers'].values())
        members = [r for r in candidates if r['animationAssetId'] in verified]
        source['sharedRun'] = True
        source['runDuration'] = layer['duration']
        source['runAliasKeys'] = sorted(r['key'] for r in members if r is not source)
        source['runAliasAssets'] = sorted(({r['animationAssetId'] for r in members} | {layer['assetId']}) - {source['animationAssetId']})
        source['runWeapons'] = sorted({r['weaponSet'] or 'base' for r in members})
        for row in members:
            if row is not source:
                row['runCanonicalKey'] = source['key']


def signature(binding):
    # IDs identify editor handles, not the sound or phase. Do not flag
    # semantically identical independent timelines as a conflict.
    return sorted(json.dumps({k:v for k,v in m.items() if k != 'id'}, sort_keys=True)
                  for m in binding['markers'])


def project(bindings, rows, *, runtime=False):
    """Project one canonical binding without modifying the author's manifest.

    Keep displaced data until an explicit Save; report conflicts before that
    action. An old alias is reusable only when its own clip identity is current.
    """
    effective = dict(bindings)
    warnings = []
    for key, row in rows.items():
        if not row.get('sharedRun'):
            continue
        row.pop('runMergeReview', None)
        aliases = row['runAliasKeys']
        existing = [(k, bindings[k]) for k in aliases if k in bindings]
        for alias, _ in existing:
            effective.pop(alias, None)
        if not existing:
            continue
        valid = [(k,b) for k,b in existing if current(b, rows[k])]
        source = bindings.get(key)
        if source is None and valid:
            # A previously configured weapon already shares the proven phase.
            # Copy normalized markers, not its absolute duration or identity.
            _, chosen = valid[0]
            source = dict(chosen, duration=row['runDuration'], **{k: row[k] for k in IDENTITY_FIELDS})
            effective[key] = source
        if source is None or not current(source, row) or len(valid) != len(existing) or any(signature(b) != signature(source) for _,b in valid):
            warnings.append(key + ': different or stale weapon Run timelines kept active until shared Run is reviewed and saved (' + ', '.join(k for k,_ in existing) + ')')
            row['runMergeReview'] = True
            if runtime:
                if key not in bindings:
                    effective.pop(key, None)
                effective.update(existing)
        else:
            warnings.append(key + ': previous weapon Run timelines will consolidate on Save')
    return effective, warnings
