"""Register only the reviewed Items-atlas drafts; preview before any write."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.economy_catalog import EconomyCatalog
from services import item_catalog
from services.gameplay_icon_library import assignments, read_map

ATLAS = 'interface_items_01_768x640_atlas'
FOOD = {
    'blueberry': 'Blueberry', 'chicken_roasted': 'Roast Chicken',
    'fried_eggs': 'Fried Eggs', 'soup': 'Soup', 'strawberry': 'Strawberry',
    'vegetable_salad': 'Vegetable Salad', 'white_berry': 'White Berry',
}
INGREDIENTS = {
    'cabbage': 'Cabbage', 'carrot': 'Carrot', 'chicken_raw': 'Raw Chicken',
    'cucumber': 'Cucumber', 'eggs': 'Eggs', 'meat': 'Meat', 'onion': 'Onion',
    'pumpkin': 'Pumpkin', 'radish': 'Radish', 'tomato': 'Tomato',
}
KEYS = {'chest_key': 'Chest Key', 'house_key': 'House Key'}


def candidates(root):
    sprites = read_map(root, ATLAS)['sprites']
    refs = assignments(root)
    rows = []
    for group, names in (('food', FOOD), ('ingredient', INGREDIENTS), ('key', KEYS)):
        for slug, name in sorted(names.items()):
            sprite = 'item.' + slug
            if sprite not in sprites or refs.get(slug) != {'atlas': ATLAS, 'sprite': sprite}:
                raise ValueError(f'No matching configured item art: {slug}')
            # Non-economic placeholders for drafts, not balanced content.
            row = dict(slug=slug, name=name, description='', kind='material', iconKey=slug,
                       subtype=('raw' if slug in {'blueberry','strawberry','white_berry'} else 'processed') if group == 'food'
                       else ('raw' if group == 'ingredient' else 'component'),
                       weightGrams=0, referencePrice=0, maxStack=1,
                       permissions=dict.fromkeys(item_catalog.FLAGS, False))
            if group == 'food':
                row['use'] = {'effect': 'pending'}
            rows.append(item_catalog.normalize(row))
    return rows


def register(catalog, rows, apply_plan=None, backup=None):
    if (apply_plan is None) != (backup is None):
        raise ValueError('Apply requires the reviewed plan and a new local backup path')
    with catalog.lock, catalog.database.connect() as db:
        if apply_plan is None:
            db.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY')
        state = catalog._state(db, lock=apply_plan is not None)
        if not state['initialized']:
            raise ValueError('The economy catalog must already be initialized')
        existing = db.execute('''
            SELECT i.item_id, i.slug, i.sku, i.draft_revision, i.published_revision, i.retired_at, r.icon_key
            FROM economy_items i LEFT JOIN economy_catalog_revisions r
              ON (r.item_id, r.revision) = (i.item_id, COALESCE(i.draft_revision, i.published_revision))
            ORDER BY i.item_id
        ''').fetchall()
        by_slug = {r['slug']:r for r in existing}
        by_icon = {r['icon_key']:r for r in existing if r['icon_key']}
        missing, present = [], []
        for row in rows:
            prior = by_slug.get(row['slug'])
            collision = by_icon.get(row['iconKey'])
            if prior is not None:
                present.append({'slug': row['slug'], 'id': prior['item_id']})
            elif collision is not None:
                raise ValueError(f"Existing item uses {row['iconKey']}: {collision['slug']}; no write")
            else:
                missing.append(row)
        plan = dict(revision=state['revision'], existingCount=len(existing), present=present,
                    add=[dict(slug=row['slug'], group='food' if 'use' in row else 'key' if row['subtype'] == 'component' else 'ingredient',
                              usable='use' in row) for row in missing])
        fingerprint = hashlib.sha256(json.dumps([plan, missing], sort_keys=True).encode()).hexdigest()
        plan['fingerprint'] = fingerprint
        if apply_plan is None:
            return plan
        if fingerprint != apply_plan:
            raise ValueError('Reviewed preview no longer matches; no write')
        if not missing:
            return dict(plan, created=[], finalRevision=state['revision'])
        counters = db.execute('SELECT kind, last_number FROM economy_item_sku_counters ORDER BY kind').fetchall()
        versions = [r['name'] for r in db.execute('SELECT name FROM economy_schema_versions ORDER BY name')]
        if '007_item_use.sql' not in versions:
            # Apply exactly the reviewed single revision, never initialize or sync other domains.
            if versions != sorted(f.name for f in catalog.database.migrations.glob('00[1-6]_*.sql')):
                raise ValueError('Unexpected economy schema; no write')
        with Path(backup).open('x', encoding='utf-8') as out:
            json.dump(dict(plan=plan, itemIndex=existing, skuCounters=counters, migrations=versions),
                      out, default=str, indent=2)
        if '007_item_use.sql' not in versions:
            db.execute('SELECT pg_advisory_xact_lock(1748021)')
            if not db.execute("SELECT 1 FROM economy_schema_versions WHERE name = '007_item_use.sql'").fetchone():
                db.execute((catalog.database.migrations / '007_item_use.sql').read_text(encoding='utf-8'))
                db.execute("INSERT INTO economy_schema_versions VALUES ('007_item_use.sql')")
        created = []
        for row in missing:
            item_id = catalog._register(db, row)
            catalog._write_draft(db, item_id, row)
            created.append({'id':item_id, 'slug':row['slug']})
        if created:
            db.execute('UPDATE economy_catalog_state SET revision = revision + 1 WHERE singleton')
        result = dict(plan, created=created, finalRevision=state['revision'] + bool(created))
    if created:
        try:
            catalog.export()
        except (OSError,ValueError,RuntimeError) as error:
            result['exportWarning'] = f'Items registered; Runtime export failed: {error}'
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply-plan')
    parser.add_argument('--backup', type=Path)
    args = parser.parse_args()
    catalog = EconomyCatalog(ROOT, SimpleNamespace())
    print(json.dumps(register(catalog, candidates(ROOT), args.apply_plan, args.backup), indent=2))


if __name__ == '__main__':
    main()
