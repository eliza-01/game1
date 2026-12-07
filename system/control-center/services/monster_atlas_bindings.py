"""Shared atlas consumers for explicit monster mesh slots, in the existing game1 DB.

The slot identity is stable across central atlas retirement/rebinding; local
texture slots remain unchanged. Bindings and mesh appearance commit together.
"""
from pathlib import Path
import re
import time
from .texture_atlas_registry import parse_filename

KIND = 'monster_texture'
PREFIX = 'shared_atlas_'


def textures(db, slug):
    rows = db.execute('''SELECT b.consumer_id,b.revision,b.synced_revision,v.id AS variant_id,
        v.filename,v.source_path,v.source_sha256,v.published_id,v.published_sha256,v.retired_at
        FROM texture_atlas_bindings b JOIN texture_atlas_variants v ON v.id=b.variant_id
        WHERE b.consumer_type=? AND substr(b.consumer_id,1,?)=? ORDER BY b.consumer_id''',
        (KIND,len(slug)+1,slug+':'))
    return [dict(id=r['consumer_id'],slot=r['consumer_id'].split(':',1)[1],
        source_path=r['source_path'],prepared_path=r['source_path'],filename=r['filename'],
        sha256=r['source_sha256'],asset_id=None if r['retired_at'] is not None else r['published_id'],
        published_sha256=r['published_sha256'],revision=r['revision'],synced_revision=r['synced_revision'],
        sharedAtlasVariantId=r['variant_id']) for r in rows]


def resolve_draft(store, slug, raw, local_slots, existing):
    """Resolve explicit catalog choices, never accept a client-supplied Image ID as authority."""
    if not isinstance(raw,dict):
        raise ValueError('meshAppearance must be an object')
    bound = {t['slot']:t['sharedAtlasVariantId'] for t in existing}
    selected = {}
    result = {}
    for name, entry in raw.items():
        if not isinstance(entry,dict):
            raise ValueError(f'{name}: expected mesh appearance settings')
        entry = dict(entry)
        slot = str(entry.get('textureSlot') or '')
        if entry.get('appearanceMode') in ('atlas','material_atlas'):
            if slot.startswith('legacy:'):
                parts = slot.split(':')
                if len(parts)!=4:
                    raise ValueError('invalid published monster atlas choice')
                _, source_slug, source_slot, image_id = parts
                with store.connect() as db:
                    source = db.execute('SELECT * FROM monster_textures WHERE monster_slug=? AND slot=?',
                        (source_slug,source_slot)).fetchone()
                if not source or not image_id.isdigit() or source['asset_id'] != image_id or not source['sha256'] or source['sha256'] != source['published_sha256']:
                    raise ValueError('published monster atlas changed; refresh the picker')
                indexed = [v for family in store.atlases.catalog() for v in family['variants'] if v['published_id']==image_id]
                if indexed:
                    if len(indexed)!=1 or indexed[0]['source_sha256']!=source['sha256']:
                        raise ValueError('conflicting atlas publication identity')
                    variant = indexed[0]
                else:
                    parsed = parse_filename(Path(source['source_path']).name)
                    key = parsed['atlasKey'] if parsed else ''
                    if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,90}',key):
                        key = re.sub(r'[^a-z0-9_]','_',f'monster_{source_slug}_{source_slot}')[:90].rstrip('_')
                    variant = store.atlases.index_existing_published_image(source_path=source['source_path'],
                        atlas_key=key,published_id=image_id,expected_sha256=source['sha256'])
                slot = f"shared:{variant['id']}:{image_id}"
            if slot.startswith('shared:'):
                parts = slot.split(':')
                if len(parts)!=3 or not parts[1].isdigit() or not parts[2].isdigit():
                    raise ValueError('invalid shared atlas choice')
                variant_id, image_id = int(parts[1]), parts[2]
                variant = store.atlases.get_variant(variant_id)
                if not variant or not variant['current'] or variant['published_id']!=image_id:
                    raise ValueError('published atlas changed; refresh the picker')
                slot = next((key for key, value in bound.items() if value==variant_id),f'{PREFIX}{variant_id}')
                if slot in local_slots:
                    raise ValueError('shared atlas slot conflicts with a local texture name')
                selected[slot] = (variant_id,image_id)
                entry['textureSlot'] = slot
            elif slot in bound:
                selected.setdefault(slot,(bound[slot],None))
        result[name] = entry
    return result, selected


def reconcile(db, slug, selected):
    """Use the Atlas Registry binding table and revisions under the monster write lock."""
    old = {r['slot']:r for r in textures(db,slug)}
    for slot,(variant_id,image_id) in selected.items():
        current = db.execute('SELECT published_id,source_sha256,published_sha256,retired_at FROM texture_atlas_variants WHERE id=?',(variant_id,)).fetchone()
        if not current or current['retired_at'] is not None or not current['published_id'] or current['source_sha256'] != current['published_sha256'] or (image_id is not None and current['published_id'] != image_id):
            raise ValueError('selected atlas is not a current published image; refresh the picker')
        if slot in old and old[slot]['sharedAtlasVariantId']==variant_id:
            continue
        consumer = slug+':'+slot
        db.execute('''INSERT INTO texture_atlas_bindings(consumer_type,consumer_id,variant_id,revision,changed_at)
            VALUES(?,?,?,?,?) ON CONFLICT(consumer_type,consumer_id) DO UPDATE SET
            variant_id=excluded.variant_id,revision=texture_atlas_bindings.revision+1,changed_at=excluded.changed_at''',
            (KIND,consumer,variant_id,1,time.time()))
    for slot in old.keys()-selected.keys():
        db.execute('DELETE FROM texture_atlas_bindings WHERE consumer_type=? AND consumer_id=?',(KIND,slug+':'+slot))
