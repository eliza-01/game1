"""Project verified actor layers into the existing Rojo source tree.

Only current job IDs belonging to the configured creator may enter Runtime.
No publication or source modification takes place here.
"""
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


def write_actor_runtime(root, rows):
    path = root / 'src/shared/animation/NativeActorLowerRegistry.luau'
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
