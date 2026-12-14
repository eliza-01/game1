"""One-shot, calibrated conversion of legacy L1 bindings to the M377 pivot.

No guessed FBX/Roblox axis conversion. Capture one correctly placed new model
with the existing Bind operation; transfer its anchor-to-pivot transform to
all old bindings. No new active schema or runtime compatibility path.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from sqlite_connection import connect
from real_estate.placement import RealEstatePlacementStore, _cframe

SLUG = 'house_level1_01'
IDENTITY = [0., 0., 0., 1., 0., 0., 0., 1., 0., 0., 0., 1.]
FIELDS = ('local_cframe_json', 'world_cframe_json', 'house_anchor_local_cframe_json')


def mul(a, b):
    return ([a[i] + sum(a[3+3*i+k]*b[k] for k in range(3)) for i in range(3)]
            + [sum(a[3+3*i+k]*b[3+3*k+j] for k in range(3))
               for i in range(3) for j in range(3)])


def inv(a):
    r = [a[3+3*j+i] for i in range(3) for j in range(3)]
    return [-sum(r[3*i+k]*a[k] for k in range(3)) for i in range(3)] + r


def normalized(a):
    a = _cframe(a, 'saved pivot')
    def unit(v):
        n = math.sqrt(sum(x*x for x in v))
        if n < .9:
            raise ValueError('invalid basis')
        return [x/n for x in v]
    x = unit(a[3:6]); y0 = a[6:9]
    d = sum(i*j for i,j in zip(x,y0))
    y = unit([i-d*j for i,j in zip(y0,x)])
    z = [x[1]*y[2]-x[2]*y[1], x[2]*y[0]-x[0]*y[2], x[0]*y[1]-x[1]*y[0]]
    if sum(i*j for i,j in zip(z,a[9:12])) < .99:
        raise ValueError('reflected or invalid pivot basis')
    return a[:3] + x + y + z


def frame(row, field):
    return normalized(json.loads(row[field]))


def near(a,b,tol=1e-4):
    return all(abs(x-y) <= tol for x,y in zip(a,b))


def old_anchor(row):
    offset = frame(row, 'house_anchor_local_cframe_json')
    # Scope only the measured M229-era L1 records, never a modern Bind.
    old_rotation = [1,0,0, 0,0,-1, 0,1,0]
    if not near(offset[3:], old_rotation, .15):
        raise ValueError(f'Plot {row["plot_index"]}: not the expected old anchor')
    return mul(frame(row, 'local_cframe_json'), offset)


def rows(db):
    return {(r['house_slug'],r['plot_index']): dict(r) for r in db.execute(
        'SELECT * FROM real_estate_placements ORDER BY house_slug,plot_index')}


def publication(root):
    data = json.loads((root/'assets/manifests/real-estate.json').read_text(encoding='utf-8'))
    house = next((h for h in data['items'] if h['slug'] == SLUG), None)
    if not house or house['skeleton'].get('primaryPart') != 'rig_carrier':
        raise ValueError('L1 requires the current rig_carrier publication')
    meshes = house['skeleton']['meshes']
    if not meshes or any(m.get('authoredPlacement', {}).get('version') != 3 for m in meshes):
        raise ValueError('L1 publication does not use shared pivot v3')
    if not all(house.get('publicationCurrent', {}).get(k) is True for k in ('model', 'house')) or not house.get('model_asset_id'):
        raise ValueError('L1 publication is not current')
    return {k: house[k] for k in ('model_sha256','model_asset_id','revision','rigAssets')}


def paths(root):
    db = root/'.control-center/game1_real_estate.db'
    if not db.is_file():
        raise ValueError('Real Estate database missing')
    folder = db.parent/'backups/m817d-level1-pivot'
    return db, folder, folder/'before.db', folder/'plan.json'


def prepare(root, plot):
    dbpath, folder, backup, plan = paths(root)
    if folder.exists():
        raise ValueError(f'Calibration backup already exists: {folder}; do not overwrite it')
    pub = publication(root)
    with connect(dbpath) as db:
        allrows = rows(db)
        target = {k:v for k,v in allrows.items() if k[0] == SLUG}
        if set(k[1] for k in target) != set(range(1,41)) or (SLUG,plot) not in target:
            raise ValueError('Expected exactly L1 Plot 01–40; no migration prepared')
        for row in target.values():
            old_anchor(row)
        folder.mkdir(parents=True)
        with connect(backup) as out:
            db.backup(out)
        shutil.copy2(root/'assets/manifests/real-estate-placements.json', folder/'before.json')
        plan.write_text(json.dumps({'referencePlot':plot,'publication':pub}, indent=2)+'\n', encoding='utf-8')
    return len(target)


def derive(before, reference):
    if reference['revision'] != before['revision']+1:
        raise ValueError('Reference Plot must be rebound exactly once')
    if abs(reference['model_scale']-before['model_scale']) > 1e-6:
        raise ValueError('Reference scale changed; preserve its original scale')
    if not near(frame(reference, 'house_anchor_local_cframe_json'), IDENTITY):
        raise ValueError('Reference was not captured using current author-pivot Bind')
    old_root = frame(before, 'local_cframe_json')
    new_root = frame(reference, 'local_cframe_json')
    # In this specific incident the root axes changed by roughly a quarter turn.
    # Refuse an accidental re-bind of the still sideways preview.
    relative = mul(inv(old_root), new_root)
    angle = math.degrees(math.acos(max(-1,min(1,(sum(relative[i] for i in (3,7,11))-1)/2))))
    if not 75 <= angle <= 105:
        raise ValueError(f'Reference root changed by {angle:.1f} degrees, expected about 90')
    # Calibrated transform from old visual anchor to new common model pivot.
    delta = mul(inv(old_anchor(before)), new_root)
    return [v/reference['model_scale'] for v in delta[:3]] + delta[3:]


def rebased(row, delta, timestamp):
    relative = [v*row['model_scale'] for v in delta[:3]] + delta[3:]
    local = normalized(mul(old_anchor(row), relative))
    world = normalized(mul(frame(row,'plot_cframe_json'),local))
    result = dict(row)
    result.update(local_cframe_json=json.dumps(local), world_cframe_json=json.dumps(world),
                  house_anchor_local_cframe_json=json.dumps(IDENTITY),
                  revision=row['revision']+1, updated_at=timestamp)
    return result


def apply(root):
    dbpath, folder, backup, planpath = paths(root)
    if not backup.is_file() or not planpath.is_file():
        raise ValueError('Run --prepare before binding the reference Plot')
    plan = json.loads(planpath.read_text(encoding='utf-8'))
    if publication(root) != plan['publication']:
        raise ValueError('L1 publication changed since calibration was prepared')
    with connect(backup) as db:
        baseline = rows(db)
    key = (SLUG, plan['referencePlot'])
    with connect(dbpath) as db:
        db.execute('BEGIN IMMEDIATE')
        current = rows(db)
        if set(current) != set(baseline):
            raise ValueError('Plot bindings were added or deleted; no migration applied')
        reference = current[key]
        delta = derive(baseline[key], reference)
        expected = {k: rebased(row,delta,reference['updated_at'])
                    for k,row in baseline.items() if k[0] == SLUG and k != key}
        # Never overwrite concurrent edits to any other row, including L2–L5.
        changed = []
        for k, row in current.items():
            if k == key:
                continue
            if k not in expected:
                if row != baseline[k]:
                    raise ValueError(f'Unrelated binding changed: {k}')
            elif row == expected[k]:
                continue  # repeat after successful migration or manifest-export failure
            elif row == baseline[k]:
                changed.append(k)
            else:
                raise ValueError(f'Binding changed since calibration: {k}')
        for k in changed:
            r = expected[k]
            db.execute('UPDATE real_estate_placements SET local_cframe_json=?, world_cframe_json=?, '
                       'house_anchor_local_cframe_json=?, revision=?, updated_at=? '
                       'WHERE house_slug=? AND plot_index=?',
                       (*(r[f] for f in FIELDS), r['revision'], r['updated_at'], *k))
    # The canonical existing exporter is the only manifest writer.
    RealEstatePlacementStore(root, None)
    return len(changed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--prepare', action='store_true')
    mode.add_argument('--apply', action='store_true')
    parser.add_argument('--reference-plot', type=int, default=1)
    args = parser.parse_args()
    if args.prepare:
        count = prepare(ROOT, args.reference_plot)
        print(f'Backup ready: {count} L1 binds. Bind Plot {args.reference_plot:02d} once with correct new model.')
    else:
        count = apply(ROOT)
        print(f'Updated {count} L1 binds. Reference preserved; other levels unchanged. Re-place previews in Studio.')


if __name__ == '__main__':
    main()
