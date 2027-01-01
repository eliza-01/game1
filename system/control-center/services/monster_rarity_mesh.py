"""Rarity-specific MeshPart appearance, independent of atlas processing.

The base rig is never cloned or published by authoring. Explicit profiles
replace the old Atlas/Tint route for that rarity; omitted meshes inherit base.
"""
import json
import time
from . import monster_mesh_appearance as policy
from . import mesh_visual_appearance as visual
from .rarity_contract import MONSTER_PROFILES

KIND = 'monster_rarity_mesh'

def init(db):
    db.execute("""CREATE TABLE IF NOT EXISTS monster_rarity_mesh_profiles (
        base_slug TEXT NOT NULL, tier TEXT NOT NULL, revision INTEGER NOT NULL,
        model_sha TEXT NOT NULL, appearance_json TEXT NOT NULL,
        PRIMARY KEY(base_slug,tier))""")

def _consumer(slug,tier,name):
    return '|'.join((slug,tier,name))

def _current(source):
    return bool(source and source.get('asset_id') and str(source['asset_id']).isdigit()
        and source.get('sha256') and source['sha256']==source.get('published_sha256'))

def _variant(db,variant_id,image_id=None):
    row=db.execute("""SELECT id,published_id,source_sha256,published_sha256,retired_at,moderation_state
        FROM texture_atlas_variants WHERE id=?""",(variant_id,)).fetchone()
    if not row or row['retired_at'] is not None or not row['published_id'] or row['source_sha256']!=row['published_sha256'] or str(row['moderation_state']).lower() in ('rejected','disapproved'):
        return None
    if image_id is not None and str(row['published_id'])!=str(image_id):return None
    return row

def _resolve(db,base,tier,name,slot,*,saving=False):
    """Return a registry-owned Image ID and optional shared variant binding."""
    own={t['slot']:t for t in base.get('textures',[])}
    if slot in own:
        source=own[slot]
        if _current(source):
            return str(source['asset_id']),None
        return None,None
    parts=slot.split(':')
    if len(parts)==3 and parts[0]=='shared' and parts[1].isdigit() and parts[2].isdigit():
        if saving:
            v=_variant(db,int(parts[1]),parts[2])
        else:
            binding=db.execute('SELECT variant_id FROM texture_atlas_bindings WHERE consumer_type=? AND consumer_id=?',(KIND,_consumer(base['slug'],tier,name))).fetchone()
            v=_variant(db,binding['variant_id']) if binding else None
        return (str(v['published_id']),v['id']) if v else (None,None)
    if len(parts)==4 and parts[0]=='legacy' and parts[3].isdigit():
        source=db.execute('SELECT * FROM monster_textures WHERE monster_slug=? AND slot=?',(parts[1],parts[2])).fetchone()
        source=dict(source) if source else None
        if _current(source) and str(source['asset_id'])==parts[3]:return parts[3],None
    return None,None

def _normalize(db,base,tier,raw,*,saving=False):
    analysis=json.loads(base.get('skeleton_json') or '{}')
    if not isinstance(raw,dict):raise ValueError('meshAppearance must be an object')
    slots={str(v.get('textureSlot') or '') for v in raw.values() if isinstance(v,dict)}
    normalized=policy.validated(analysis,raw,slots)
    resolved={}; bindings={}
    for name,entry in normalized.items():
        row=dict(entry)
        if visual.uses_atlas(row['appearanceMode']):
            id,variant=_resolve(db,base,tier,name,row['textureSlot'],saving=saving)
            if not id:raise ValueError(name+': choose a current published atlas')
            row['assetId']=id
            if variant:bindings[_consumer(base['slug'],tier,name)]=variant
        resolved[name]=row
    return normalized,resolved,bindings

def _view(db,base,row):
    raw=json.loads(row['appearance_json'])
    ready=False
    if raw and row['model_sha']==base['model_sha256'] and base['status']=='PUBLISHED':
        try:
            _normalize(db,base,row['tier'],raw)
            ready=True
        except (ValueError,TypeError,KeyError):pass
    # Reflect an explicitly rebound registry variant in the picker.
    for name,entry in raw.items():
        if str(entry.get('textureSlot','')).startswith('shared:'):
            id,variant=_resolve(db,base,row['tier'],name,entry['textureSlot'])
            if variant:entry['textureSlot']=f'shared:{variant}:{id}'
    return {'revision':row['revision'],'meshAppearance':raw,'ready':ready,
            'status':'READY' if ready else ('REVIEW' if raw else 'BASE')}

def rows(db,base):
    return {row['tier']:_view(db,base,row) for row in db.execute(
        'SELECT * FROM monster_rarity_mesh_profiles WHERE base_slug=?',(base['slug'],))}

def runtime(store,db):
    result={}; bases={}
    for row in db.execute('SELECT * FROM monster_rarity_mesh_profiles ORDER BY base_slug,tier'):
        slug=row['base_slug']
        if slug not in bases:
            source=db.execute('SELECT * FROM monsters WHERE slug=?',(slug,)).fetchone()
            bases[slug]=store._decorate(db,source) if source else None
        base=bases[slug]
        if not base or base['status']!='PUBLISHED':continue
        raw=json.loads(row['appearance_json'])
        if not raw:continue
        resolved={}; review=[]
        if row['model_sha']!=base['model_sha256']:
            review.append('Base model changed; review Mesh appearance')
        else:
            for name,entry in raw.items():
                try:
                    _,mesh,_=_normalize(db,base,row['tier'],{name:entry})
                    resolved.update(mesh)
                except (ValueError,KeyError,TypeError) as error:review.append(str(error))
        result.setdefault(slug,{})[row['tier']]={'modelAssetId':str(base['model_asset_id']),
            'revision':row['revision'],'meshes':resolved,'meshCount':len(base['meshParts']),
            'review':'; '.join(review)[:240]}
    return result

def save(store,payload):
    keys={'baseMonsterId','baseRevision','tier','expectedRevision','meshAppearance'}
    if not isinstance(payload,dict) or set(payload)!=keys or payload['tier'] not in MONSTER_PROFILES:raise ValueError('invalid rarity mesh appearance request')
    slug,tier=payload['baseMonsterId'],payload['tier']
    with store.connect() as db:
        db.execute('BEGIN IMMEDIATE')
        source=db.execute('SELECT * FROM monsters WHERE slug=?',(slug,)).fetchone()
        if not source or type(payload['baseRevision']) is not int or source['revision']!=payload['baseRevision']:raise ValueError('monster model changed; refresh catalog')
        base=store._decorate(db,source)
        old=db.execute('SELECT * FROM monster_rarity_mesh_profiles WHERE base_slug=? AND tier=?',(slug,tier)).fetchone()
        revision=old['revision'] if old else 0
        if type(payload['expectedRevision']) is not int or payload['expectedRevision']!=revision:raise ValueError('stale rarity revision; refresh catalog')
        normalized,_,bindings=_normalize(db,base,tier,payload['meshAppearance'],saving=True)
        prefix=slug+'|'+tier+'|'
        existing=db.execute('SELECT consumer_id,variant_id FROM texture_atlas_bindings WHERE consumer_type=? AND substr(consumer_id,1,?)=?',(KIND,len(prefix),prefix)).fetchall()
        for row in existing:
            if row['consumer_id'] not in bindings:
                db.execute('DELETE FROM texture_atlas_bindings WHERE consumer_type=? AND consumer_id=?',(KIND,row['consumer_id']))
        for consumer,variant in bindings.items():
            db.execute("""INSERT INTO texture_atlas_bindings(consumer_type,consumer_id,variant_id,revision,changed_at)
                VALUES(?,?,?,?,?) ON CONFLICT(consumer_type,consumer_id) DO UPDATE SET variant_id=excluded.variant_id,
                revision=texture_atlas_bindings.revision+1,changed_at=excluded.changed_at
                WHERE texture_atlas_bindings.variant_id!=excluded.variant_id""",(KIND,consumer,variant,1,time.time()))
        encoded=json.dumps(normalized,ensure_ascii=False,sort_keys=True,separators=(',',':'))
        db.execute("""INSERT INTO monster_rarity_mesh_profiles VALUES(?,?,?,?,?)
            ON CONFLICT(base_slug,tier) DO UPDATE SET revision=excluded.revision,
            model_sha=excluded.model_sha,appearance_json=excluded.appearance_json""",
            (slug,tier,revision+1,base['model_sha256'],encoded))
        row=db.execute('SELECT * FROM monster_rarity_mesh_profiles WHERE base_slug=? AND tier=?',(slug,tier)).fetchone()
        return _view(db,base,row)

def remove_model(db,slug):
    prefix=slug+'|'
    for table in ('texture_atlas_bindings','texture_atlas_consumer_options'):
        db.execute(f'DELETE FROM {table} WHERE consumer_type=? AND substr(consumer_id,1,?)=?',(KIND,len(prefix),prefix))
    db.execute('DELETE FROM monster_rarity_mesh_profiles WHERE base_slug=?',(slug,))
