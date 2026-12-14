"""Restore the reviewed atlas publication identity lost during M803d.

No existing publication or MySQL audit row is modified. The reviewed row and
its original slug were verified in the 2026-12-11 17:20:50 diagnostic snapshot.
Run with Control Center stopped. Refuse to infer identity for changed rows.
"""
from __future__ import annotations

from datetime import datetime, timezone
from pathlib import Path
import json
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from sqlite_connection import connect
from migrations.m452_buildings_keep_two import snapshot_db
from services.location_publication_audit_keys import fingerprint, pin_row, load_pins, resolve_pin

SOURCE = 'texture_atlas_legacy_publications'
SOURCE_ID = 1
CURRENT = 'christmas_tree_01'
ORIGINAL = 'christmas_tree'
PROVENANCE = '0efaf7dbf6c7367c6a6ba7785887d978fc18accbeb15ee0d3ef3dd760b3370ae'


def migrate(root: Path = ROOT):
    path = root / '.control-center/game1.db'
    if not path.is_file():
        raise ValueError('authoring database missing')
    with connect(path) as db:
        row = db.execute(f'SELECT * FROM {SOURCE} WHERE id=?', (SOURCE_ID,)).fetchone()
        if row is None:
            return {'ok': True, 'status': 'reviewed historical row absent; nothing to restore'}
        row = dict(row)
        if row['consumer_id'] != CURRENT or fingerprint(SOURCE, row) != PROVENANCE:
            raise ValueError('M817a historical row differs from reviewed snapshot; do not guess its identity')
        existing = load_pins(db, SOURCE).get(SOURCE_ID)
        if existing is not None:
            if resolve_pin(SOURCE, row, existing) != ORIGINAL:
                raise ValueError('M817a conflicting existing historical key')
            return {'ok': True, 'status': 'already restored'}
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    backup = root / '.control-center/backups' / ('m817a_audit_' + stamp) / 'game1.db'
    snapshot_db(path, backup)
    with connect(path) as db:
        db.execute('BEGIN IMMEDIATE')
        current = dict(db.execute(f'SELECT * FROM {SOURCE} WHERE id=?', (SOURCE_ID,)).fetchone())
        if current != row:
            raise ValueError('M817a historical row changed during migration; backup preserved')
        pin_row(db, SOURCE, current, ORIGINAL)
    return {'ok': True, 'status': 'restored', 'source': f'{SOURCE}/{SOURCE_ID}',
            'historicalSlug': ORIGINAL, 'backup': backup.relative_to(root).as_posix()}


if __name__ == '__main__':
    print(json.dumps(migrate(), ensure_ascii=False, indent=2))
