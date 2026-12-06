"""M760: authoring-only variant drafts. No runtime or asset publication.

The v4 processor contract has not been recovered yet. A recipe is stored as
bounded scalar data, not interpreted or certified as executable. The draft
status is intentionally never READY. Only the base owns gameplay resources.
"""
from __future__ import annotations

import hashlib
import json
import math
import re
import time
from threading import RLock

from . import monster_mesh_appearance

mutation_lock = RLock()  # serializes authoring across the single Host Agent
TIERS = ('hard', 'rare', 'mystic', 'immortal', 'hero')
KEY = re.compile(r'[A-Za-z][A-Za-z0-9_]{0,63}\Z')
VERSION = re.compile(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,63}\Z')


def init(db):
    db.execute('''CREATE TABLE IF NOT EXISTS monster_evolution_drafts(
        variant_id TEXT PRIMARY KEY,
        base_slug TEXT NOT NULL,
        tier TEXT NOT NULL CHECK(tier IN ('hard','rare','mystic','immortal','hero')),
        revision INTEGER NOT NULL CHECK(revision > 0),
        appearance_json TEXT NOT NULL,
        source_signature TEXT NOT NULL,
        updated_at REAL NOT NULL,
        UNIQUE(base_slug,tier)
    )''')


def assert_base_available(db, slug):
    if db.execute('SELECT 1 FROM monster_evolution_drafts WHERE variant_id=?', (slug,)).fetchone():
        raise ValueError('slug reserved by a monster evolution draft: ' + slug)


def assert_no_dependents(db, slug):
    rows = db.execute('SELECT variant_id FROM monster_evolution_drafts WHERE base_slug=? ORDER BY variant_id', (slug,)).fetchall()
    if rows:
        raise ValueError('remove evolution drafts first: ' + ', '.join(r['variant_id'] for r in rows))


def _base(store, db, slug):
    row = db.execute('SELECT * FROM monsters WHERE slug=?', (slug,)).fetchone()
    if not row:
        raise ValueError('unknown base monster: ' + slug)
    return store._decorate(db, row)


def _sources(base):
    # Only current, published colour atlas slots. Existing appearance policy
    # already excludes unused textures of fully explicit material-only rigs.
    return {t['slot']: dict(assetId=str(t['asset_id']), sha256=t['sha256'], revision=t['revision'])
            for t in monster_mesh_appearance.active_textures(base)
            if t.get('asset_id') and t.get('published_sha256') == t.get('sha256') and t.get('sha256')}


def _json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'), allow_nan=False)


def _signature(base):
    # Stats/name edits do not invalidate appearance; source or mesh binding
    # changes do. This is intentionally conservative about model revisions.
    data = {'modelAssetId': base['model_asset_id'], 'modelSha256': base['model_sha256'],
            'sources': _sources(base), 'meshAppearance': base['meshAppearance']}
    return hashlib.sha256(_json(data).encode('utf-8')).hexdigest()


def _appearance(raw, sources):
    if not isinstance(raw, dict) or set(raw) != {'schemaVersion','processorVersion','atlases'}:
        raise ValueError('expected schemaVersion, processorVersion and atlases')
    if type(raw['schemaVersion']) is not int or raw['schemaVersion'] != 1:
        raise ValueError('unsupported draft schema version')
    version = raw['processorVersion']
    if not isinstance(version, str) or not VERSION.fullmatch(version):
        raise ValueError('invalid processor version')
    atlases = raw['atlases']
    if not isinstance(atlases, dict) or not 1 <= len(atlases) <= 64:
        raise ValueError('select 1–64 source atlas slots')
    result = {}
    for slot, recipe in atlases.items():
        if slot not in sources:
            raise ValueError('unknown or unpublished source atlas: ' + str(slot))
        if not isinstance(recipe, dict) or set(recipe) != {'source','parameters'} or recipe['source'] != sources[slot]:
            raise ValueError('source atlas changed; refresh selection: ' + slot)
        params = recipe['parameters']
        if not isinstance(params, dict) or not 1 <= len(params) <= 64:
            raise ValueError('expected bounded scalar recipe parameters')
        for name, value in params.items():
            if not isinstance(name, str) or not KEY.fullmatch(name):
                raise ValueError('invalid recipe parameter name')
            if type(value) is not bool and (type(value) not in (int,float) or abs(value) > 1e6 or not math.isfinite(value)):
                raise ValueError('recipe parameter must be a finite bounded number or boolean')
        if version == 'tint-lab-v4-exact':
            ranges = {'hue':(-180,180),'sat':(0,2),'val':(0,2),'bright':(-1,1),
                      'exposure':(-3,3),'contrast':(0,3),'gamma':(.2,3),'red':(0,2),
                      'green':(0,2),'blue':(0,2),'black':(0,.95),'white':(.05,1),
                      'opacity':(0,1),'poster':(0,32),'threshold':(-1,1)}
            flags = {'gray','sepia','invert'}
            if set(params) != set(ranges) | flags:
                raise ValueError('incomplete v4 recipe')
            if any(type(params[key]) is not bool for key in flags) or any(
                type(params[key]) not in (int,float) or not low <= params[key] <= high
                for key,(low,high) in ranges.items()):
                raise ValueError('invalid v4 recipe parameter')
            if params['white'] <= params['black'] or params['poster'] % 1:
                raise ValueError('invalid v4 levels or posterize')
        result[slot] = {'source': sources[slot], 'parameters': params}
    return {'schemaVersion': 1, 'processorVersion': version, 'atlases': result}


def _view(store, db, row):
    base = _base(store, db, row['base_slug'])
    return {'variantId': row['variant_id'], 'baseMonsterId': row['base_slug'], 'tier': row['tier'],
            'revision': row['revision'], 'appearance': json.loads(row['appearance_json']),
            'status': 'DRAFT' if base['status'] == 'PUBLISHED' and row['source_signature'] == _signature(base) else 'REVIEW',
            'runtimeReady': False, 'updatedAt': row['updated_at'], 'base': base}


def catalog(store):
    with store.connect() as db:
        bases = []
        for row in db.execute('SELECT * FROM monsters ORDER BY name_en,slug').fetchall():
            base = store._decorate(db, row)
            bases.append({'baseMonsterId': base['slug'], 'nameEn': base['name_en'], 'nameRu': base['name_ru'],
                          'baseRevision': base['revision'], 'status': base['status'], 'modelAssetId': str(base['model_asset_id']), 'sources': _sources(base)})
        rows = db.execute('SELECT * FROM monster_evolution_drafts ORDER BY base_slug,tier').fetchall()
        return {'schemaVersion': 1, 'tiers': list(TIERS), 'runtimeReady': False,
                'bases': bases, 'items': [_view(store, db, row) for row in rows]}


def save(store, payload):
    if not isinstance(payload, dict) or set(payload) != {'baseMonsterId','tier','expectedRevision','baseRevision','appearance'}:
        raise ValueError('invalid variant draft fields; gameplay overrides are not supported')
    slug, tier = payload['baseMonsterId'], payload['tier']
    if not isinstance(slug, str) or not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug) or tier not in TIERS:
        raise ValueError('invalid base monster or tier')
    variant_id = slug + '_' + tier
    if len(variant_id) > 64:
        raise ValueError('variant slug exceeds 64 characters')
    with mutation_lock, store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        base = _base(store, db, slug)
        if base['status'] != 'PUBLISHED':
            raise ValueError('base monster must have current published resources')
        if type(payload['baseRevision']) is not int or payload['baseRevision'] != base['revision']:
            raise ValueError('stale base revision; refresh catalog')
        if db.execute('SELECT 1 FROM monsters WHERE slug=?', (variant_id,)).fetchone():
            raise ValueError('variant slug conflicts with existing base monster')
        old = db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (variant_id,)).fetchone()
        if old and (old['base_slug'] != slug or old['tier'] != tier):
            raise ValueError('variant slug conflict')
        revision = old['revision'] if old else 0
        if type(payload['expectedRevision']) is not int or payload['expectedRevision'] != revision:
            raise ValueError('stale variant revision; refresh catalog')
        appearance = _appearance(payload['appearance'], _sources(base))
        encoded, signature = _json(appearance), _signature(base)
        if old and old['appearance_json'] == encoded and old['source_signature'] == signature:
            return _view(store, db, old)
        db.execute('''INSERT INTO monster_evolution_drafts VALUES(?,?,?,?,?,?,?)
            ON CONFLICT(variant_id) DO UPDATE SET revision=excluded.revision,
            appearance_json=excluded.appearance_json,source_signature=excluded.source_signature,updated_at=excluded.updated_at''',
            (variant_id, slug, tier, revision+1, encoded, signature, time.time()))
        return _view(store, db, db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (variant_id,)).fetchone())


def remove(store, payload):
    if not isinstance(payload, dict) or set(payload) != {'variantId','expectedRevision'}:
        raise ValueError('expected variantId and expectedRevision')
    with mutation_lock, store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (payload['variantId'],)).fetchone()
        if not row or type(payload['expectedRevision']) is not int or row['revision'] != payload['expectedRevision']:
            raise ValueError('missing draft or stale revision; refresh catalog')
        db.execute('DELETE FROM monster_evolution_drafts WHERE variant_id=?', (row['variant_id'],))
        return {'ok': True, 'variantId': row['variant_id']}
