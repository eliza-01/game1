"""Revisioned appearance recipes and portable runtime projection.

No generated Roblox assets or opaque content are persisted here. Native runtime
acceptance remains separate from recipe eligibility.
"""
from __future__ import annotations

import base64
import hashlib
import json
import math
import re
import time
from threading import RLock
from io import BytesIO

from PIL import Image

from . import monster_mesh_appearance, game_balance, rarity_contract, monster_models, monster_rarity_atlas, monster_rarity_mesh
from .rarity_contract import TIERS, MONSTER_PROFILES as PROFILES

mutation_lock = RLock()  # serializes authoring across the single Host Agent
KEY = re.compile(r'[A-Za-z][A-Za-z0-9_]{0,63}\Z')
VERSION = re.compile(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,63}\Z')


def init(db):
    monster_rarity_atlas.init(db)
    monster_rarity_mesh.init(db)
    profiles = ','.join(repr(tier) for tier in PROFILES)
    schema = f"""CREATE TABLE IF NOT EXISTS monster_evolution_drafts(
        variant_id TEXT PRIMARY KEY,
        base_slug TEXT NOT NULL,
        tier TEXT NOT NULL CHECK(tier IN ({profiles})),
        revision INTEGER NOT NULL CHECK(revision > 0),
        appearance_json TEXT NOT NULL,
        source_signature TEXT NOT NULL,
        updated_at REAL NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1 CHECK(enabled IN (0,1)),
        preview_json TEXT NOT NULL DEFAULT '{{}}',
        UNIQUE(base_slug,tier)
    )"""
    # SQLite cannot alter the tier CHECK. Upgrade legacy schemas atomically;
    # variant IDs are opaque and do not change even if they end in _hard.
    installed = db.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='monster_evolution_drafts'").fetchone()
    if not installed:
        db.execute(schema)
        return
    columns = {row[1] for row in db.execute('PRAGMA table_info(monster_evolution_drafts)')}
    sql = installed[0]
    if {'enabled', 'preview_json'} <= columns and all(repr(tier) in sql for tier in PROFILES) and not any(
            repr(old) in sql for old in rarity_contract.LEGACY_MONSTER):
        return
    if db.execute("SELECT 1 FROM sqlite_master WHERE tbl_name='monster_evolution_drafts' "
                  "AND type IN ('trigger','index') AND sql IS NOT NULL").fetchone():
        raise ValueError('Cannot migrate monster rarity with custom indexes or triggers')
    legacy_when = ' '.join(f'WHEN {old!r} THEN {new!r}' for old,new in rarity_contract.LEGACY_MONSTER.items())
    enabled = 'enabled' if 'enabled' in columns else '1'
    previews = 'preview_json' if 'preview_json' in columns else "'{}'"
    db.execute('SAVEPOINT tint_profile_migration')
    try:
        db.execute('ALTER TABLE monster_evolution_drafts RENAME TO monster_evolution_drafts_before_rarity')
        db.execute(schema)
        db.execute(f'''INSERT INTO monster_evolution_drafts
            (variant_id,base_slug,tier,revision,appearance_json,source_signature,updated_at,enabled,preview_json)
            SELECT variant_id,base_slug,CASE tier {legacy_when} ELSE tier END,
            revision,appearance_json,source_signature,updated_at,{enabled},{previews}
            FROM monster_evolution_drafts_before_rarity''')
        db.execute('DROP TABLE monster_evolution_drafts_before_rarity')
        db.execute('RELEASE tint_profile_migration')
    except Exception:
        db.execute('ROLLBACK TO tint_profile_migration')
        db.execute('RELEASE tint_profile_migration')
        raise


def assert_base_available(db, slug):
    if db.execute('SELECT 1 FROM monster_evolution_drafts WHERE variant_id=?', (slug,)).fetchone():
        raise ValueError('slug reserved by a monster evolution draft: ' + slug)


def assert_no_dependents(db, slug):
    rows = db.execute('SELECT variant_id FROM monster_evolution_drafts WHERE base_slug=? ORDER BY variant_id', (slug,)).fetchall()
    if rows:
        raise ValueError('remove evolution drafts first: ' + ', '.join(r['variant_id'] for r in rows))
    monster_rarity_atlas.remove_model(db,slug)
    monster_rarity_mesh.remove_model(db,slug)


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


# Only editor thumbnails; not runtime atlas assets. The pixels are sampled
# from the existing Studio processor buffers, never reprocessed here.
MAX_PREVIEWS = 4
MAX_PREVIEW_SIDE = 96
NEUTRAL = dict(hue=0,sat=1,val=1,bright=0,exposure=0,contrast=1,gamma=1,
               red=1,green=1,blue=1,black=0,white=1,opacity=1,gray=False,
               sepia=False,invert=False)


def _adjusted(recipe):
    p = recipe['parameters']
    return (any(p.get(k) != v for k,v in NEUTRAL.items()) or
            p.get('threshold', 0) >= 0 or p.get('poster', 2) >= 2)


def _previews(raw, appearance):
    expected = {data['source']['assetId'] for data in appearance['atlases'].values()}
    if not isinstance(raw, dict) or len(raw) > MAX_PREVIEWS or set(raw) - expected:
        raise ValueError('invalid preview atlas IDs or count')
    result = {}
    for asset_id, sample in raw.items():
        if not isinstance(sample, dict) or set(sample) != {'width','height','before','after'}:
            raise ValueError('invalid atlas preview fields')
        w,h = sample['width'],sample['height']
        if any(type(n) is not int or not 1 <= n <= MAX_PREVIEW_SIDE for n in (w,h)):
            raise ValueError('atlas preview dimensions exceed budget')
        pair = {'width':w,'height':h}
        for side in ('before','after'):
            pixels = sample[side]
            if not isinstance(pixels,str) or len(pixels) != w*h*8 or not re.fullmatch(r'[0-9a-fA-F]+',pixels):
                raise ValueError('invalid atlas preview RGBA pixels')
            with Image.frombytes('RGBA',(w,h),bytes.fromhex(pixels)) as image, BytesIO() as output:
                image.save(output,format='PNG')
                pair[side]='data:image/png;base64,'+base64.b64encode(output.getvalue()).decode('ascii')
        result[asset_id]=pair
    return result


def _eligible(base, row, appearance):
    sources = _sources(base)
    if (base['status'] != 'PUBLISHED' or row['source_signature'] != _signature(base)
            or appearance['processorVersion'] != 'tint-lab-v4-exact'
            or not sources or set(appearance['atlases']) != set(sources)):
        return False
    try:
        _appearance(appearance, sources)
    except (ValueError, KeyError, TypeError):
        return False
    seen = {}
    for recipe in appearance['atlases'].values():
        asset_id = recipe['source']['assetId']
        if asset_id in seen and seen[asset_id] != recipe:
            return False  # one source ID cannot receive two different recipes
        seen[asset_id] = recipe
    return True


def runtime_profiles(store, db):
    """Only exact, current profiles; OFF and neutral retain identity without a bake."""
    bases, result = {}, {}
    for row in db.execute('SELECT * FROM monster_evolution_drafts ORDER BY base_slug,tier'):
        slug = row['base_slug']
        if slug not in bases:
            bases[slug] = _base(store, db, slug)
        base = bases[slug]
        appearance = json.loads(row['appearance_json'])
        if not _eligible(base, row, appearance):
            continue
        result.setdefault(slug, {})[row['tier']] = {
            'variantId': row['variant_id'], 'revision': row['revision'],
            'modelAssetId': str(base['model_asset_id']), 'enabled': bool(row['enabled']),
            'processorVersion': appearance['processorVersion'],
            'atlases': {slot: {**recipe, 'adjusted': _adjusted(recipe)}
                        for slot, recipe in appearance['atlases'].items()},
        }
    return result


def export_runtime(store, db=None):
    """Separate server-only registry; never rewrite base identity or user assets."""
    with mutation_lock:
        if db is None:
            with store.connect() as connection:
                return export_runtime(store, connection)
        modes, atlas_profiles = monster_rarity_atlas.runtime(store,db)
        payload = _json({'schemaVersion': 1, 'profiles': runtime_profiles(store, db), 'modes': modes, 'atlasProfiles': atlas_profiles, 'meshProfiles': monster_rarity_mesh.runtime(store,db)})
        text = ('-- generated by monster_evolution.py. do not edit by hand.\n'
                'local HttpService = game:GetService("HttpService")\n'
                f'local data = HttpService:JSONDecode([==[{payload}]==])\n'
                'return table.freeze(data)\n')
        path = store.root / 'src/server/monster/MonsterTintRegistry.luau'
        path.parent.mkdir(parents=True, exist_ok=True)
        if not path.exists() or path.read_text(encoding='utf-8') != text:
            game_balance.atomic(path, text)
        return path


def read_runtime(root):
    """Read the generated projection, not the editor thumbnails or raw drafts."""
    path = root / 'src/server/monster/MonsterTintRegistry.luau'
    if not path.exists():
        return {}
    text = path.read_text(encoding='utf-8')
    try:
        data = json.loads(text.split('JSONDecode([==[', 1)[1].split(']==])', 1)[0])
        return data['profiles'] if data['schemaVersion'] == 1 and isinstance(data['profiles'], dict) else {}
    except (ValueError, KeyError, IndexError, TypeError):
        return {}


def _runtime_state(view, projection):
    if not view['canEnable']:
        return 'REVIEW'
    item = projection.get(view['baseMonsterId'], {}).get(view['tier'])
    if not item or item['revision'] != view['revision']:
        return 'PENDING_EXPORT'
    if not view['enabled']:
        return 'OFF'
    return 'SOURCE' if view['adjustedSlots'] == 0 else 'EXPORTED'


def _view(store, db, row, previews=False, base=None, projection=None):
    base = base if base is not None else _base(store, db, row['base_slug'])
    appearance = json.loads(row['appearance_json'])
    sources = _sources(base)
    fresh = base['status'] == 'PUBLISHED' and row['source_signature'] == _signature(base)
    exact = appearance['processorVersion'] == 'tint-lab-v4-exact'
    eligible = _eligible(base, row, appearance)
    adjusted = sum(_adjusted(r) for r in appearance['atlases'].values()) if exact else None
    thumbnails = json.loads(row['preview_json'])
    view = {'variantId': row['variant_id'], 'baseMonsterId': row['base_slug'], 'tier': row['tier'],
            'revision': row['revision'], 'appearance': appearance,
            'status': 'DRAFT' if fresh else 'REVIEW',
            'enabled': bool(row['enabled']), 'runtimeReady': False, 'updatedAt': row['updated_at'], 'base': base,
            'canEnable': eligible,
            'adjustedSlots': adjusted,
            'previewCount': len(thumbnails)}
    view['runtimeState'] = _runtime_state(view, projection if projection is not None else read_runtime(store.root))
    if previews:
        view['previews'] = thumbnails
    return view


def catalog(store, slug=None, previews=False):
    with store.connect() as db:
        bases, decorated, usage = [], {}, {}
        if (store.root / 'config/balance/gameplay.json').is_file():
            data = game_balance.load(store.root)
            index = monster_models.ModelIndex([dict(m) for m in db.execute('SELECT slug,name_en FROM monsters')])
            for profile in data['monsters']:
                model = index.direct(data, profile)
                if model:
                    usage.setdefault(model['slug'], []).append({k: profile[k] for k in ('id','level','nameEn','rarity','type')})
        query = 'SELECT * FROM monsters'
        where, args = (' WHERE slug=?', (slug,)) if slug else ('', ())
        for row in db.execute(query+where+' ORDER BY name_en,slug', args).fetchall():
            base = store._decorate(db, row)
            decorated[base['slug']] = base
            bases.append({'baseMonsterId': base['slug'], 'nameEn': base['name_en'], 'nameRu': base['name_ru'],
                          'baseRevision': base['revision'], 'status': base['status'], 'modelAssetId': str(base['model_asset_id']), 'sources': _sources(base), 'appearanceMode': monster_rarity_atlas.mode(db,base['slug']), 'atlasNames': monster_rarity_atlas.names(base), 'rarityAtlases': monster_rarity_atlas.rows(db,base), 'meshProfiles': monster_rarity_mesh.rows(db,base), 'databaseProfiles': sorted(usage.get(base['slug'], []), key=lambda x:(x['level'],x['id']))})
        where = ' WHERE base_slug=?' if slug else ''
        rows = db.execute('SELECT * FROM monster_evolution_drafts'+where+' ORDER BY base_slug,tier', args).fetchall()
        projection = read_runtime(store.root)
        return {'schemaVersion': 1, 'tiers': list(TIERS), 'profiles': list(PROFILES), 'runtimeReady': False, 'runtimeMode': 'SESSION_OPAQUE_UNVERIFIED',
                'bases': bases, 'items': [_view(store, db, row, previews, decorated.get(row['base_slug']), projection) for row in rows]}


def _save(store, payload):
    required = {'baseMonsterId','tier','expectedRevision','baseRevision','appearance'}
    if not isinstance(payload, dict) or not required <= set(payload) or set(payload) - required - {'enabled','previews'}:
        raise ValueError('invalid variant draft fields; gameplay overrides are not supported')
    slug, tier = payload['baseMonsterId'], payload['tier']
    if not isinstance(slug, str) or not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug) or tier not in PROFILES:
        raise ValueError('invalid base monster or tier')
    with mutation_lock, store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        base = _base(store, db, slug)
        if base['status'] != 'PUBLISHED':
            raise ValueError('base monster must have current published resources')
        if type(payload['baseRevision']) is not int or payload['baseRevision'] != base['revision']:
            raise ValueError('stale base revision; refresh catalog')
        old = db.execute('SELECT * FROM monster_evolution_drafts WHERE base_slug=? AND tier=?', (slug, tier)).fetchone()
        variant_id = old['variant_id'] if old else slug + '_' + tier
        if len(variant_id) > 64:
            raise ValueError('variant slug exceeds 64 characters')
        if db.execute('SELECT 1 FROM monsters WHERE slug=?', (variant_id,)).fetchone():
            raise ValueError('variant slug conflicts with existing base monster')
        if not old and db.execute('SELECT 1 FROM monster_evolution_drafts WHERE variant_id=?', (variant_id,)).fetchone():
            raise ValueError('variant slug conflict')
        revision = old['revision'] if old else 0
        if type(payload['expectedRevision']) is not int or payload['expectedRevision'] != revision:
            raise ValueError('stale variant revision; refresh catalog')
        enabled = payload.get('enabled', bool(old['enabled']) if old else True)
        if type(enabled) is not bool:
            raise ValueError('enabled must be boolean')
        appearance = _appearance(payload['appearance'], _sources(base))
        if (tier == 'common' or ('enabled' in payload and enabled)) and (appearance['processorVersion'] != 'tint-lab-v4-exact' or set(appearance['atlases']) != set(_sources(base))):
            raise ValueError('Enabled profiles and Common require the exact v4 recipe for all published source slots')
        encoded, signature = _json(appearance), _signature(base)
        unchanged = old and old['appearance_json'] == encoded and old['source_signature'] == signature
        preview_json = _json(_previews(payload['previews'], appearance)) if 'previews' in payload else (old['preview_json'] if unchanged else '{}')
        if unchanged and bool(old['enabled']) == enabled and old['preview_json'] == preview_json:
            return _view(store, db, old)
        db.execute('''INSERT INTO monster_evolution_drafts (variant_id,base_slug,tier,revision,appearance_json,source_signature,updated_at,enabled,preview_json) VALUES(?,?,?,?,?,?,?,?,?)
            ON CONFLICT(variant_id) DO UPDATE SET revision=excluded.revision,
            appearance_json=excluded.appearance_json,source_signature=excluded.source_signature,updated_at=excluded.updated_at,enabled=excluded.enabled,preview_json=excluded.preview_json''',
            (variant_id, slug, tier, revision+1, encoded, signature, time.time(), int(enabled), preview_json))
        return _view(store, db, db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (variant_id,)).fetchone())


def _set_enabled(store, payload):
    if not isinstance(payload, dict) or set(payload) != {'variantId','expectedRevision','enabled'} or type(payload['enabled']) is not bool:
        raise ValueError('expected variantId, expectedRevision and boolean enabled')
    with mutation_lock, store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (payload['variantId'],)).fetchone()
        if not row or type(payload['expectedRevision']) is not int or row['revision'] != payload['expectedRevision']:
            raise ValueError('missing profile or stale revision; refresh catalog')
        view = _view(store, db, row)
        if payload['enabled']:
            base = view['base']
            appearance = view['appearance']
            if not view['canEnable']:
                raise ValueError('profile requires review in Studio before enabling')
            _appearance(appearance, _sources(base))
        if view['enabled'] == payload['enabled']:
            return view
        db.execute('UPDATE monster_evolution_drafts SET enabled=?,revision=revision+1,updated_at=? WHERE variant_id=?',
                   (int(payload['enabled']), time.time(), row['variant_id']))
        return _view(store, db, db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (row['variant_id'],)).fetchone())


def _remove(store, payload):
    if not isinstance(payload, dict) or set(payload) != {'variantId','expectedRevision'}:
        raise ValueError('expected variantId and expectedRevision')
    with mutation_lock, store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('SELECT * FROM monster_evolution_drafts WHERE variant_id=?', (payload['variantId'],)).fetchone()
        if not row or type(payload['expectedRevision']) is not int or row['revision'] != payload['expectedRevision']:
            raise ValueError('missing draft or stale revision; refresh catalog')
        db.execute('DELETE FROM monster_evolution_drafts WHERE variant_id=?', (row['variant_id'],))
        return {'ok': True, 'variantId': row['variant_id']}


def _mutate_and_export(store, operation, payload):
    # The DB is authoritative. If filesystem publication fails, do not report
    # success; an idempotent refresh/restart rebuilds the projection from DB.
    with mutation_lock:
        result = operation(store, payload)
        try:
            export_runtime(store)
        except OSError as error:
            raise ValueError(f'Profile saved but runtime export failed; restart agent and refresh: {error}') from error
        if 'canEnable' in result:
            result['runtimeState'] = _runtime_state(result, read_runtime(store.root))
        return result


def save(store, payload):
    return _mutate_and_export(store, _save, payload)


def set_enabled(store, payload):
    return _mutate_and_export(store, _set_enabled, payload)


def remove(store, payload):
    return _mutate_and_export(store, _remove, payload)


def edit_rarity_atlas(store, operation, payload, credentials=None):
    with mutation_lock:
        handler={'mode':monster_rarity_atlas.set_mode,'import':monster_rarity_atlas.import_files,'publish':monster_rarity_atlas.publish,'remove':monster_rarity_atlas.remove}[operation]
        result=handler(store,payload,credentials) if operation=='publish' else handler(store,payload)
        export_runtime(store)
        return result


def save_mesh_profile(store,payload):
    return _mutate_and_export(store,monster_rarity_mesh.save,payload)
