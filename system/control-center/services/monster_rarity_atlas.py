"""Per-model Atlas/Tint mode and authored rarity image bindings."""
from pathlib import Path
import re
from . import monster_mesh_appearance
from .rarity_contract import MONSTER_PROFILES
from .texture_atlas_registry import parse_filename, image_metadata

NAME = re.compile(r"(?P<base>[a-z0-9][a-z0-9_]{0,80})_(?P<w>[1-9][0-9]*)x(?P<h>[1-9][0-9]*)_atlas_(?P<tier>common|uncommon|rare|mystic|immortal|hero)\.(?:png|jpe?g)$",re.I)
KIND='monster_rarity_atlas'


def init(db):
    db.execute("""CREATE TABLE IF NOT EXISTS monster_appearance_modes (
        base_slug TEXT PRIMARY KEY, mode TEXT NOT NULL CHECK(mode IN ('tint','atlas')))""")
    db.execute("""CREATE TABLE IF NOT EXISTS monster_rarity_atlas_sources (
        consumer_id TEXT PRIMARY KEY, base_slug TEXT NOT NULL, tier TEXT NOT NULL, slot TEXT NOT NULL,
        source_asset_id TEXT NOT NULL, source_sha256 TEXT NOT NULL, UNIQUE(base_slug,tier,slot))""")


def mode(db, slug):
    row=db.execute('SELECT mode FROM monster_appearance_modes WHERE base_slug=?',(slug,)).fetchone()
    return row[0] if row else 'tint'


def sources(base):
    return {t['slot']:t for t in monster_mesh_appearance.active_textures(base)
            if t.get('asset_id') and t.get('sha256') and t.get('published_sha256')==t['sha256']}


def names(base):
    entries=sources(base); slug=base['slug']
    return {slot:slug if len(entries)==1 else slug+'_'+slot.lower() for slot in entries}


def consumer(slug,tier,slot): return '|'.join((slug,tier,slot))


def rows(db, base):
    entries=sources(base); out=[]
    for row in db.execute("""SELECT s.*,v.id AS variant_id,v.filename,v.published_id,v.source_sha256 AS image_sha,
            v.published_sha256,v.retired_at,v.moderation_state, r.source_sha256 AS replacement_sha
            FROM monster_rarity_atlas_sources s JOIN texture_atlas_bindings b ON b.consumer_type=? AND b.consumer_id=s.consumer_id
            JOIN texture_atlas_variants v ON b.variant_id=v.id LEFT JOIN texture_atlas_replacements r ON v.id=r.variant_id
            WHERE s.base_slug=? ORDER BY s.tier,s.slot""",(KIND,base['slug'])):
        src=entries.get(row['slot']); fresh=bool(src and row['source_asset_id']==str(src['asset_id']) and row['source_sha256']==src['sha256'])
        published=bool(row['published_id'] and row['retired_at'] is None and row['image_sha']==row['published_sha256'] and str(row['moderation_state']).lower() not in ('rejected','disapproved'))
        out.append(dict(tier=row['tier'],slot=row['slot'],variantId=row['variant_id'],filename=row['filename'],
            assetId=str(row['published_id'] or ''),ready=bool(fresh and published),fresh=fresh,published=published,
            replacementPending=bool(row['replacement_sha'] and row['replacement_sha']!=row['image_sha']),moderation=row['moderation_state']))
    return out


def runtime(store,db):
    modes={row['base_slug']:row['mode'] for row in db.execute('SELECT m.* FROM monster_appearance_modes m JOIN monsters b ON b.slug=m.base_slug')}
    profiles={}
    for slug,selected in modes.items():
        if selected!='atlas':continue
        row=db.execute('SELECT * FROM monsters WHERE slug=?',(slug,)).fetchone()
        if not row:continue
        base=store._decorate(db,row); source=sources(base)
        if base['status']!='PUBLISHED' or not source:continue
        available={(x['tier'],x['slot']):x for x in rows(db,base) if x['ready']}
        for tier in MONSTER_PROFILES:
            recipes={}
            for slot,t in source.items():
                replacement=available.get((tier,slot))
                recipes[slot]={'source':{'assetId':str(t['asset_id']),'sha256':t['sha256'],'revision':t['revision']},'adjusted':bool(replacement)}
                if replacement:recipes[slot]['replacementAssetId']=replacement['assetId']
            # Same source ID must not get two different outcomes on the same monster.
            by_id={}; valid=True
            for recipe in recipes.values():
                id=recipe['source']['assetId']; target=recipe.get('replacementAssetId')
                if id in by_id and by_id[id]!=target:valid=False;break
                by_id[id]=target
            if valid and any(x['adjusted'] for x in recipes.values()):
                profiles.setdefault(slug,{})[tier]={'variantId':slug+'_atlas_'+tier,'revision':1,'modelAssetId':str(base['model_asset_id']),
                    'enabled':True,'processorVersion':'physical-atlas','atlases':recipes}
    return modes,profiles


def _base(store,db,slug,expected):
    row=db.execute('SELECT * FROM monsters WHERE slug=?',(slug,)).fetchone()
    if not row or type(expected) is not int or row['revision']!=expected:raise ValueError('monster model changed; refresh catalog')
    return store._decorate(db,row)


def set_mode(store,payload):
    if not isinstance(payload,dict) or set(payload)!={'baseMonsterId','mode','baseRevision'} or payload['mode'] not in ('tint','atlas'):
        raise ValueError('expected monster, Atlas/Tint mode and base revision')
    with store.connect() as db:
        _base(store,db,payload['baseMonsterId'],payload['baseRevision'])
        db.execute('INSERT INTO monster_appearance_modes VALUES(?,?) ON CONFLICT(base_slug) DO UPDATE SET mode=excluded.mode',(payload['baseMonsterId'],payload['mode']))
    return {'ok':True}


def import_files(store,payload):
    if not isinstance(payload,dict) or set(payload)!={'baseMonsterId','baseRevision','sourcePaths'} or not isinstance(payload['sourcePaths'],list) or not 1<=len(payload['sourcePaths'])<=64:
        raise ValueError('choose one or more rarity atlas files')
    slug=payload['baseMonsterId']
    with store.connect() as db:
        base=_base(store,db,slug,payload['baseRevision']); prefixes=names(base); entries=sources(base)
        if mode(db,slug)!='atlas':raise ValueError('switch monster to Atlas mode first')
    reverse={v:k for k,v in prefixes.items()}; planned={}
    for raw in payload['sourcePaths']:
        if not isinstance(raw,str):raise ValueError('invalid atlas path')
        path=Path(raw).resolve(); m=NAME.fullmatch(path.name)
        if not path.is_file() or not m or m['base'].lower() not in reverse:
            raise ValueError('expected '+', '.join(k+'_<width>x<height>_atlas_<rarity>.png' for k in reverse))
        tier=m['tier'].lower();slot=reverse[m['base'].lower()]; key=(tier,slot)
        if key in planned:raise ValueError('choose one atlas per rarity and source slot')
        parsed=parse_filename(path.name);image_metadata(path,parsed)
        planned[key]=path
    for (tier,slot),path in planned.items():
        variant=store.atlases.register_file(str(path)); id=variant['id']; code=consumer(slug,tier,slot); src=entries[slot]
        store.atlases.bind(KIND,code,id,allow_unpublished=True)
        with store.connect() as db:
            db.execute("""INSERT INTO monster_rarity_atlas_sources VALUES(?,?,?,?,?,?)
              ON CONFLICT(consumer_id) DO UPDATE SET source_asset_id=excluded.source_asset_id,source_sha256=excluded.source_sha256""",
              (code,slug,tier,slot,str(src['asset_id']),src['sha256']))
    return {'ok':True,'imported':len(planned)}


def publish(store,payload,credentials):
    if not isinstance(payload,dict) or set(payload)!={'baseMonsterId','baseRevision','variantIds'} or not isinstance(payload['variantIds'],list) or not payload['variantIds']:
        raise ValueError('select rarity atlas to publish')
    if any(type(x) is not int for x in payload['variantIds']):raise ValueError('invalid atlas ID')
    with store.connect() as db:
        base=_base(store,db,payload['baseMonsterId'],payload['baseRevision']); assigned={x['variantId']:x for x in rows(db,base) if x['fresh']}
        if mode(db,base['slug'])!='atlas':raise ValueError('switch monster to Atlas mode first')
    ids=set(payload['variantIds'])
    if not ids<=assigned.keys():raise ValueError('atlas is no longer assigned to this monster')
    for id in sorted(ids):
        variant=store.atlases.get_variant(id)
        if variant['replacementPending']:raise ValueError('changed shared atlas requires explicit Atlas Registry replacement review')
        if not variant['current']:store.atlases.publish_initial(id,credentials('game1 rarity atlas'),'game1 monster rarity atlas')
    return {'ok':True}


def remove(store,payload):
    if not isinstance(payload,dict) or set(payload)!={'baseMonsterId','baseRevision','tier','slot'}:raise ValueError('expected monster, rarity and source slot')
    with store.connect() as db:
        _base(store,db,payload['baseMonsterId'],payload['baseRevision'])
        if payload['tier'] not in MONSTER_PROFILES or not isinstance(payload['slot'],str):raise ValueError('invalid rarity or source slot')
        code=consumer(payload['baseMonsterId'],payload['tier'],payload['slot'])
        db.execute('DELETE FROM monster_rarity_atlas_sources WHERE consumer_id=?',(code,))
    store.atlases.unbind(KIND,code)
    return {'ok':True}


def remove_model(db,slug):
    for row in db.execute('SELECT consumer_id FROM monster_rarity_atlas_sources WHERE base_slug=?',(slug,)).fetchall():
        for table in ('texture_atlas_bindings','texture_atlas_consumer_options'):
            db.execute(f'DELETE FROM {table} WHERE consumer_type=? AND consumer_id=?',(KIND,row[0]))
    db.execute('DELETE FROM monster_rarity_atlas_sources WHERE base_slug=?',(slug,))
    db.execute('DELETE FROM monster_appearance_modes WHERE base_slug=?',(slug,))
