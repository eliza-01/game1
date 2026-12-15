"""One-shot, calibrated conversion of legacy house bindings to the M377 pivot.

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
TARGETS = {f'house_level{level}_01' for level in range(1, 5)}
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


def anchor_group(row):
    # Pre-M229 captures only stored the old Model pivot. Treat them as a
    # separate calibration cohort, never invent a missing mesh anchor.
    if row['house_anchor_local_cframe_json'] is None:
        return 'root'
    offset = frame(row, 'house_anchor_local_cframe_json')
    if near(offset, IDENTITY):
        return 'current'
    old_rotation = [1,0,0, 0,0,-1, 0,1,0]
    if not near(offset[3:], old_rotation, .15):
        raise ValueError(f'Plot {row["plot_index"]}: not the expected old anchor')
    return 'mesh'


def old_anchor(row):
    group = anchor_group(row)
    if group == 'current':
        raise ValueError(f'Plot {row["plot_index"]}: already uses the current pivot')
    root = frame(row, 'local_cframe_json')
    return root if group == 'root' else mul(root, frame(row, 'house_anchor_local_cframe_json'))


def rows(db):
    return {(r['house_slug'],r['plot_index']): dict(r) for r in db.execute(
        'SELECT * FROM real_estate_placements ORDER BY house_slug,plot_index')}


def publication(root, slug=SLUG):
    data = json.loads((root/'assets/manifests/real-estate.json').read_text(encoding='utf-8'))
    house = next((h for h in data['items'] if h['slug'] == slug), None)
    if not house or house['skeleton'].get('primaryPart') != 'rig_carrier':
        raise ValueError(f'{slug} requires the current rig_carrier publication')
    meshes = house['skeleton']['meshes']
    if not meshes or any(m.get('authoredPlacement', {}).get('version') != 3 for m in meshes):
        raise ValueError(f'{slug} publication does not use shared pivot v3')
    required = ('model', 'house') if slug == SLUG else ('model',)
    if not all(house.get('publicationCurrent', {}).get(k) is True for k in required) or not house.get('model_asset_id'):
        raise ValueError(f'{slug} publication is not current')
    return {k: house[k] for k in ('model_sha256','model_asset_id','revision','rigAssets')}


def paths(root, slug=SLUG):
    if slug not in TARGETS:
        raise ValueError(f'Unsupported migration house: {slug}')
    db = root/'.control-center/game1_real_estate.db'
    if not db.is_file():
        raise ValueError('Real Estate database missing')
    folder = db.parent/'backups'/('m817d-level1-pivot' if slug == SLUG else f'm817o-{slug}-pivot')
    return db, folder, folder/'before.db', folder/'plan.json'


def reference_plots(target, preferred=None):
    groups = {}
    for key, row in sorted(target.items()):
        group = anchor_group(row)
        if group != 'current':
            groups.setdefault(group, []).append(key[1])
    if not groups:
        raise ValueError('No legacy bindings to migrate')
    if preferred is not None and not any(preferred in plots for plots in groups.values()):
        raise ValueError('Reference Plot must have a legacy binding')
    return {group: preferred if preferred in plots else plots[0] for group, plots in groups.items()}


def prepare(root, plot=None, slug=SLUG):
    dbpath, folder, backup, plan = paths(root, slug)
    if folder.exists():
        raise ValueError(f'Calibration backup already exists: {folder}; do not overwrite it')
    pub = publication(root, slug)
    with connect(dbpath) as db:
        db.execute('BEGIN')
        allrows = rows(db)
        target = {k:v for k,v in allrows.items() if k[0] == slug}
        if slug == SLUG and (set(k[1] for k in target) != set(range(1,41)) or any(anchor_group(row) != 'mesh' for row in target.values())):
            raise ValueError('Expected exactly L1 Plot 01–40 with old mesh anchors; no migration prepared')
        refs = reference_plots(target, plot)
        folder.mkdir(parents=True)
        with connect(backup) as out:
            db.backup(out)
        shutil.copy2(root/'assets/manifests/real-estate-placements.json', folder/'before.json')
        plan.write_text(json.dumps({'houseSlug':slug,'referencePlots':refs,'publication':pub}, indent=2)+'\n', encoding='utf-8')
    return sum(anchor_group(row) != 'current' for row in target.values())


def derive(before, reference):
    # Only the final confirmed capture matters; repeated authoring corrections
    # before Apply are valid. Keep the immutable legacy backup as the baseline.
    if reference['revision'] <= before['revision']:
        raise ValueError(
            f"Reference Plot {before['plot_index']:02d} needs a fresh Bind "
            f"after Prepare (revision {before['revision']} -> {reference['revision']})")
    if abs(reference['model_scale']-before['model_scale']) > 1e-6:
        raise ValueError('Reference scale changed; preserve its original scale')
    if reference['plot_volume'] != before['plot_volume'] or not near(frame(reference, 'plot_cframe_json'), frame(before, 'plot_cframe_json')):
        raise ValueError('Reference Plot frame changed; preserve its original plot')
    if reference['anchored'] != before['anchored']:
        raise ValueError('Reference anchored flag changed')
    if anchor_group(reference) != 'current':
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


def apply(root, slug=SLUG):
    dbpath, folder, backup, planpath = paths(root, slug)
    if not backup.is_file() or not planpath.is_file():
        raise ValueError('Run --prepare before binding the reference Plot')
    plan = json.loads(planpath.read_text(encoding='utf-8'))
    if plan.get('houseSlug', SLUG) != slug or publication(root, slug) != plan['publication']:
        raise ValueError(f'{slug} publication changed since calibration was prepared')
    with connect(backup) as db:
        baseline = rows(db)
    # Read the completed M817d plan format too; never rewrite its backup.
    refs = plan.get('referencePlots') or {'mesh': plan['referencePlot']}
    target = {k:v for k,v in baseline.items() if k[0] == slug}
    groups = {anchor_group(row) for row in target.values()} - {'current'}
    if set(refs) != groups or any(anchor_group(target[slug, p]) != group for group,p in refs.items()):
        raise ValueError('Calibration plan does not cover the legacy binding cohorts')
    reference_keys = {(slug, p) for p in refs.values()}
    with connect(dbpath) as db:
        db.execute('BEGIN IMMEDIATE')
        current = rows(db)
        # New migrations are scoped to one house. Other house types may be
        # calibrated independently; only their own transactions can write them.
        if slug != SLUG:
            baseline = target
            current = {k:v for k,v in current.items() if k[0] == slug}
        if set(current) != set(baseline):
            raise ValueError('Plot bindings were added or deleted; no migration applied')
        deltas = {}
        for group, p in refs.items():
            before, reference = baseline[slug,p], current[slug,p]
            try:
                deltas[group] = derive(before, reference)
            except ValueError as exc:
                raise ValueError(f'{slug} Plot {p:02d} ({group}): {exc}') from exc
            print(f"{slug} Plot {p:02d} ({group}): reference validated, "
                  f"revision {before['revision']} -> {reference['revision']}")
        expected = {}
        for k,row in target.items():
            group = anchor_group(row)
            if k not in reference_keys and group in deltas:
                expected[k] = rebased(row, deltas[group], current[slug,refs[group]]['updated_at'])
        changed = []
        for k, row in current.items():
            if k in reference_keys:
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
    mode.add_argument('--inspect', action='store_true')
    parser.add_argument('--house', choices=sorted(TARGETS), default=SLUG)
    parser.add_argument('--reference-plot', type=int)
    args = parser.parse_args()
    if args.inspect:
        publication(ROOT, args.house)
        dbpath, folder, _, _ = paths(ROOT, args.house)
        if folder.exists():
            raise ValueError(f'Calibration backup already exists: {folder}; use its existing plan')
        with connect(dbpath) as db:
            target = {k:v for k,v in rows(db).items() if k[0] == args.house}
        refs = reference_plots(target, args.reference_plot)
        print(f'{args.house}: {len(target)} bindings; reference plots {refs}')
    elif args.prepare:
        count = prepare(ROOT, args.reference_plot, args.house)
        plan = json.loads(paths(ROOT, args.house)[3].read_text(encoding='utf-8'))
        print(f'Backup ready: {count} {args.house} legacy binds.')
        for group, plot in plan['referencePlots'].items():
            print(f'Bind Plot {plot:02d} at least once with correct new model (final verified Bind is used) ({group} cohort).')
    else:
        count = apply(ROOT, args.house)
        print(f'Updated {count} {args.house} binds. References preserved; other levels unchanged. Re-place previews in Studio.')


if __name__ == '__main__':
    main()
