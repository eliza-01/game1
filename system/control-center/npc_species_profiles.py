"""NPC species profile ownership; visual keys remain immutable.

The existing stats/behavior tables are authoritative. Shared profiles address
those rows by species key, not model key. Conflicting historical profiles are
never merged automatically. The migration archives originals before moving rows.
"""
from mnpc_asset_naming import species_slug, species_name, model_variant


def init(db, schema='main'):
    db.execute(f'''CREATE TABLE IF NOT EXISTS {schema}.npc_species_profiles(
        species_slug TEXT PRIMARY KEY, name_en TEXT NOT NULL, name_ru TEXT NOT NULL,
        state TEXT NOT NULL CHECK(state IN ('shared','conflict'))
    )''')


def exists(db, schema='main'):
    return db.execute(f"SELECT 1 FROM {schema}.sqlite_master WHERE type='table' AND name='npc_species_profiles'").fetchone() is not None


def by_species(db, key, schema='main'):
    if not exists(db, schema):
        return None
    return db.execute(f'SELECT * FROM {schema}.npc_species_profiles WHERE species_slug=?', (key,)).fetchone()


def profile(db, slug, schema='main'):
    return by_species(db, species_slug(slug), schema)


def owner(db, slug):
    row = profile(db, slug)
    return str(row['species_slug']) if row and row['state'] == 'shared' else slug


def members(db, species, schema='main'):
    return sorted((r for r in db.execute(f'SELECT slug,name_en,name_ru FROM {schema}.monsters')
                   if species_slug(r['slug']) == species), key=lambda r: (model_variant(r['slug']), r['slug']))


def _rows(db, table, slug, schema):
    return [tuple((k,r[k]) for k in r.keys() if k != 'monster_slug')
            for r in db.execute(f'SELECT * FROM {schema}.{table} WHERE monster_slug=? ORDER BY 1,2', (slug,))]


def _identity(row):
    return (species_name(row['name_en'], row['slug']), species_name(row['name_ru'], row['slug']))


def pending(db, schema='main'):
    keys = sorted({species_slug(r['slug']) for r in db.execute(f'SELECT slug FROM {schema}.monsters')})
    return [key for key in keys if by_species(db, key, schema) is None]


def _move_profile(db, key, variants, source, schema):
    slugs = {r['slug'] for r in variants}
    if source not in slugs:
        raise ValueError(f'{source}: not a variant of {key}')
    for table in ('monster_stats', 'monster_behavior'):
        if key not in slugs and _rows(db, table, key, schema):
            raise ValueError(f'{key}: occupied unowned species profile in {table}')
        for slug in slugs - {source}:
            db.execute(f'DELETE FROM {schema}.{table} WHERE monster_slug=?', (slug,))
        if key != source:
            db.execute(f'UPDATE {schema}.{table} SET monster_slug=? WHERE monster_slug=?', (key,source))


def migrate(db, schema='main'):
    init(db, schema)
    result = {}
    for key in pending(db, schema):
        variants = members(db, key, schema)
        first = variants[0]
        baseline = (_identity(first), *(_rows(db, t, first['slug'], schema) for t in ('monster_stats','monster_behavior')))
        conflict = any((_identity(r), *(_rows(db,t,r['slug'],schema) for t in ('monster_stats','monster_behavior'))) != baseline for r in variants[1:])
        mode = 'conflict' if conflict else 'shared'
        if not conflict:
            _move_profile(db, key, variants, first['slug'], schema)
        db.execute(f'INSERT INTO {schema}.npc_species_profiles VALUES (?,?,?,?)', (key,*baseline[0],mode))
        result[key] = mode
    return result


def resolve(db, key, source, schema='main'):
    """Explicit operator choice, called only under a backed-up transaction."""
    row = by_species(db, key, schema)
    if not row or row['state'] != 'conflict':
        raise ValueError(f'{key}: no unresolved species conflict')
    variants = members(db, key, schema)
    chosen = next((r for r in variants if r['slug'] == source), None)
    if not chosen:
        raise ValueError(f'{source}: not a variant of {key}')
    _move_profile(db, key, variants, source, schema)
    db.execute(f'UPDATE {schema}.npc_species_profiles SET state=\'shared\',name_en=?,name_ru=? WHERE species_slug=?', (*_identity(chosen),key))


def delete_variant(db, slug):
    """Deleting one visual never deletes the surviving species profile."""
    row = profile(db, slug)
    if not row or row['state'] == 'conflict':
        key = slug
    else:
        key = str(row['species_slug'])
        if len(members(db, key)) > 1:
            return
    for table in ('monster_stats','monster_behavior'):
        db.execute(f'DELETE FROM {table} WHERE monster_slug=?', (key,))
    if row and len(members(db, species_slug(slug))) <= 1:
        db.execute('DELETE FROM npc_species_profiles WHERE species_slug=?', (species_slug(slug),))
