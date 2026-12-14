"""One-shot retirement of two Location Assets; never edits a Studio Place.

Run with Control Center stopped. Existing publication/source archives and
independent atlas assets survive. No aliases redirect old objects to _03.
"""
from __future__ import annotations

import json
import shutil
import sqlite3
import sys
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from migrations.m452_buildings_keep_two import snapshot_db
from services.location_streaming_config import LocationStreamingConfig, validate_settings

KEEP = 'christmas_tree_03'
RETIRE = frozenset({'christmas_tree_01', 'christmas_tree_02'})
DB = '.control-center/game1.db'
REGISTRY = 'src/shared/world/LocationAssetRegistry.luau'
MANIFEST = 'assets/manifests/location-assets.json'
STREAMING = 'config/location_streaming.json'
LAYOUT = 'assets/manifests/deco-layout-latest.json'
INSPECTIONS = 'assets/manifests/location-assets-fbx'


def migrate(root: Path = ROOT) -> dict:
    root = root.resolve()
    db_path = root / DB
    if not db_path.is_file():
        raise ValueError(f'authoring SQLite missing: {db_path}')
    with closing(sqlite3.connect(db_path)) as db:
        assets = dict(db.execute('SELECT slug,category FROM location_assets'))
        if assets.get(KEEP) != 'tree' or any(assets.get(s, 'tree') != 'tree' for s in RETIRE):
            raise ValueError('expected Christmas Tree 03 and only tree registrations; refusing deletion')
        aliases = dict(db.execute('SELECT old_slug,current_slug FROM location_asset_slug_aliases'))
    # The unnumbered legacy name was renamed to _01; retire that alias too.
    old_aliases = {old for old, current in aliases.items() if old in RETIRE or current in RETIRE}
    retired_names = RETIRE | {old for old in old_aliases if old not in assets}
    present = sorted(RETIRE & assets.keys())
    streaming = LocationStreamingConfig(root)
    settings = streaming.read() if streaming.path.is_file() else None
    lod_removed = []
    if settings is not None:
        for section in ('modes', 'assetDistances'):
            for slug in sorted(retired_names & settings[section].keys()):
                del settings[section][slug]
                lod_removed.append(f'{section}/{slug}')
        validate_settings(settings)
    layout_path = root / LAYOUT
    layout = json.loads(layout_path.read_text(encoding='utf-8')) if layout_path.is_file() else None
    removed_layout = 0
    if layout is not None:
        if not isinstance(layout.get('records'), list):
            raise ValueError('invalid latest deco layout; refusing deletion')
        original = layout['records']
        layout['records'] = [r for r in original if r.get('locationAssetId') not in retired_names]
        removed_layout = len(original) - len(layout['records'])
        if removed_layout:
            layout['summary']['placed'] = len(layout['records'])
    inspections = [f'{INSPECTIONS}/{slug}.json' for slug in sorted(retired_names)
                   if (root / INSPECTIONS / f'{slug}.json').is_file()]
    # Re-export even on a repeated run, in case the previous export was interrupted.
    from location_asset_store import LocationAssetStore
    from services.location_publication_audit_keys import freeze_before_identity_change
    if not (present or old_aliases or lod_removed or removed_layout or inspections):
        LocationAssetStore(root).export()
        return {'ok': True, 'alreadyMigrated': True, 'retained': KEEP}

    backup = root / '.control-center/backups' / (
        'm803d_christmas_trees_' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    backup.mkdir(parents=True, exist_ok=False)
    snapshot_db(db_path, backup / 'game1.db')
    for relative in (REGISTRY, MANIFEST, STREAMING, LAYOUT, *inspections):
        path = root / relative
        if path.is_file():
            target = backup / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
    print(f'[M803d] recovery backup: {backup}', file=sys.stderr, flush=True)
    store = LocationAssetStore(root)
    keep_before = store.get(KEEP)
    retired = []
    for slug in present:
        retired.append({'slug': slug, 'archive': store.delete(slug)['archived']})
    if lod_removed:
        streaming._write(settings)  # Existing validated atomic config writer.
    if removed_layout:
        layout_path.write_text(json.dumps(layout, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    for relative in inspections:
        (root / relative).unlink()
    # Delete aliases last so an interrupted run can still recognize old names.
    with store.connect() as db:
        for slug in RETIRE:
            freeze_before_identity_change(db, slug)
            db.execute('DELETE FROM location_asset_slug_aliases WHERE old_slug=? OR current_slug=?', (slug, slug))
    store.export()
    snapshot = store.snapshot()
    actual = {row['slug'] for row in snapshot['items']}
    if actual != set(assets) - RETIRE or store.get(KEEP) != keep_before:
        raise RuntimeError('M803d postcondition failed; inspect recovery backup')
    if any(old in RETIRE or current in RETIRE for old, current in snapshot['aliases'].items()):
        raise RuntimeError('M803d stale retired alias')
    report = {'ok': True, 'retained': KEEP, 'retired': retired,
              'removedAliases': sorted(old_aliases), 'removedLodSettings': lod_removed,
              'removedLatestLayoutRecords': removed_layout, 'archivedInspections': inspections,
              'backup': backup.relative_to(root).as_posix(), 'workspaceChanged': False,
              'cloudAssetsDeleted': False, 'sourceFilesDeleted': False, 'atlasVariantsPreserved': True}
    (backup / 'migration-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return report


if __name__ == '__main__':
    print(json.dumps(migrate(), ensure_ascii=False, indent=2))
