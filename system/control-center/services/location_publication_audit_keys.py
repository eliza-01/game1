"""Durable per-publication audit identity, independent of active slug aliases.

Only completed Location publications and Location-owned legacy atlas imports
participate. SQLite row identity and immutable source provenance are checked on
read; a pin cannot silently authorize reassignment to a different asset.
"""
from __future__ import annotations

from hashlib import sha256
import json
from services.asset_audit_historical_identity import slug_at_publication

TABLE = 'location_publication_audit_keys'
# Stable provenance columns (not the mutable authoring slug).
SOURCES = {
    'location_asset_publications': ('asset_slug', 'published_at',
        ('id', 'kind', 'revision', 'asset_id', 'operation_path', 'sha256', 'published_at')),
    'texture_atlas_legacy_publications': ('consumer_id', 'imported_at',
        ('id', 'consumer_type', 'source_sha256', 'image_asset_id', 'imported_at')),
}


def _exists(db, name):
    return db.execute('SELECT 1 FROM sqlite_master WHERE type=\'table\' AND name=?', (name,)).fetchone() is not None


def ensure_schema(db):
    db.execute(f'''CREATE TABLE IF NOT EXISTS {TABLE} (
        source_table TEXT NOT NULL, source_id INTEGER NOT NULL,
        original_slug TEXT NOT NULL, current_slug TEXT NOT NULL,
        provenance_sha256 TEXT NOT NULL,
        PRIMARY KEY(source_table, source_id))''')


def fingerprint(table, row):
    columns = SOURCES[table][2]
    return sha256(json.dumps([row[column] for column in columns],
                             ensure_ascii=False, separators=(',', ':')).encode('utf-8')).hexdigest()


def load_pins(db, table):
    if table not in SOURCES or not _exists(db, TABLE):
        return {}
    return {int(row['source_id']): dict(row) for row in db.execute(
        f'SELECT * FROM {TABLE} WHERE source_table=?', (table,))}


def resolve_pin(table, row, pin):
    current = str(row[SOURCES[table][0]])
    if pin['current_slug'] != current or pin['provenance_sha256'] != fingerprint(table, row):
        raise ValueError(f'location audit identity provenance mismatch: {table}/{row["id"]} ({current})')
    return pin['original_slug']


def pin_row(db, table, row, original_slug):
    ensure_schema(db)
    raw = db.execute(f'SELECT * FROM {TABLE} WHERE source_table=? AND source_id=?',
                     (table, row['id'])).fetchone()
    existing = dict(raw) if raw is not None else None
    if existing is not None:
        if resolve_pin(table, row, existing) != original_slug:
            raise ValueError(f'conflicting historical audit key: {table}/{row["id"]}')
        return False
    db.execute(f'INSERT INTO {TABLE} VALUES (?,?,?,?,?)',
               (table, row['id'], original_slug, row[SOURCES[table][0]], fingerprint(table, row)))
    return True


def freeze_before_identity_change(db, slug):
    """Pin original keys before rename/retirement while aliases are available.

    Caller owns the authoring transaction. Active aliases can subsequently be
    removed without changing any surviving audit event or reserving old slugs.
    """
    if not any(_exists(db, table) for table in SOURCES):
        return
    ensure_schema(db)
    aliases = ([dict(row) for row in db.execute('SELECT old_slug,current_slug,renamed_at FROM location_asset_slug_aliases')]
               if _exists(db, 'location_asset_slug_aliases') else [])
    for table, (key, time, _) in SOURCES.items():
        if not _exists(db, table):
            continue
        condition = " AND consumer_type='location_asset'" if key == 'consumer_id' else ''
        pins = load_pins(db, table)
        for raw in db.execute(f'SELECT * FROM {table} WHERE {key}=?{condition}', (slug,)):
            row = dict(raw)
            asset = row['image_asset_id'] if key == 'consumer_id' else row['asset_id']
            if not str(asset or '').isdigit():
                continue  # pending publication has no immutable audit event yet
            existing = pins.get(int(row['id']))
            if existing is not None:
                resolve_pin(table, row, existing)
            else:
                pin_row(db, table, row, slug_at_publication(slug, row[time], aliases))


def record_rename(db, old_slug, new_slug):
    """Update only the mutable pointer, never the original audit identity."""
    db.execute(f'UPDATE {TABLE} SET current_slug=? WHERE current_slug=?', (new_slug, old_slug))
