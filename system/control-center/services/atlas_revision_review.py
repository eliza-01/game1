"""Read-only comparison and explicit revision switch of a shared Atlas Registry identity."""
from pathlib import Path
import hashlib
import json
import shutil
import tempfile
import time

from PIL import Image
from sqlite_connection import connect as connect_sqlite
from services.atlas_source_review import image_preview
from services.texture_atlas_registry import _UPLOAD_LOCK, digest, image_metadata


class AtlasRevisionReview:
    def __init__(self, registry):
        self.registry = registry

    def _current(self, variant_id):
        variant = self.registry.get_variant(variant_id)
        if not variant or variant['retired']:
            raise ValueError('unknown active atlas variant')
        return variant

    def _source(self, variant, sha):
        if not sha or len(sha) != 64 or any(c not in '0123456789abcdef' for c in sha):
            return None
        root = self.registry.root
        archive = root / 'assets/source/texture-atlases' / variant['atlas_key'] / variant['resolution']
        candidates = [root / variant['source_path'], archive / variant['filename']]
        candidates.extend(sorted((archive / 'revisions' / sha).glob('*')))
        for path in candidates:
            path = path.resolve()
            if path.is_relative_to(root) and path.is_file() and digest(path) == sha:
                return path
        return None

    def _impact(self, variant):
        vid = variant['id']
        consumers = self.registry.consumers(vid)
        blockers = []
        with self.registry.connect() as db:
            if db.execute('SELECT 1 FROM texture_atlas_pending_uploads WHERE variant_id=?', (vid,)).fetchone():
                blockers.append('Previous upload unresolved; reconcile Open Cloud operation first.')
            if db.execute('SELECT 1 FROM texture_atlas_variants WHERE published_id=? AND id<>? AND retired_at IS NULL',
                          (variant['published_id'], vid)).fetchone():
                blockers.append('Image ID has multiple active atlas identities. Resolve shared identity first.')
            if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='location_assets'").fetchone():
                for row in db.execute('SELECT slug,mesh_options_json FROM location_assets ORDER BY slug'):
                    for mesh, settings in sorted(json.loads(row['mesh_options_json'] or '{}').items()):
                        if isinstance(settings, dict) and settings.get('atlasVariantId') == vid:
                            consumers.append({'consumer_type':'location_mesh', 'consumer_id':row['slug']+':'+mesh,
                                              'revision':0})
            tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if {'character_appearances','armor_piece_variants'} <= tables:
                for r in db.execute("""SELECT a.id,p.piece_id,p.gender,p.revision FROM character_appearances a
                        LEFT JOIN armor_piece_variants p ON p.appearance_id=a.id WHERE a.atlas_variant_id=?
                        ORDER BY a.id,p.piece_id,p.gender""", (vid,)):
                    consumers.append({'consumer_type':'character_appearance',
                        'consumer_id':f'{r["piece_id"]}:{r["gender"]}' if r['piece_id'] else r['id'],
                        'revision':r['revision'] or 0})
            if {'character_appearances','characters','armor_pieces','armor_piece_variants'} <= tables:
                appearance_ids = {r[0] for r in db.execute('SELECT id FROM character_appearances WHERE atlas_variant_id=?',(vid,))}
                if appearance_ids:
                    armor = [dict(r) for r in db.execute("""SELECT p.set_id,v.gender,v.appearance_id FROM armor_piece_variants v
                        JOIN armor_pieces p ON p.id=v.piece_id ORDER BY p.set_id,v.gender""") if r['appearance_id'] in appearance_ids]
                    for row in db.execute("SELECT id,gender,revision,assembly_json FROM characters WHERE visual_mode='assembly' ORDER BY id"):
                        recipe = json.loads(row['assembly_json'] or '{}')
                        faces = recipe.get('face_parts') or {}
                        if any(isinstance(part,dict) and part.get('appearanceId') in appearance_ids for part in faces.values()) or any(
                            a['set_id']==recipe.get('armor_set_id') and a['gender'] in (row['gender'],'unisex') for a in armor):
                            consumers.append({'consumer_type':'character_assembly','consumer_id':row['id'],'revision':row['revision']})
            if 'mnpc_lod1' in tables:
                for r in db.execute('SELECT kind,slug,revision FROM mnpc_lod1 WHERE atlas_variant_id=? ORDER BY kind,slug',(vid,)):
                    consumers.append({'consumer_type':'mnpc_lod1','consumer_id':r['kind']+':'+r['slug'],'revision':r['revision']})
                    blockers.append(f'Pinned MNPC LOD1 {r["kind"]}:{r["slug"]}: revise through LOD Manager first.')
            # Direct historical texture rows remain active only if the owner
            # does not resolve through a shared registry binding instead.
            legacy_queries = (
                ('weapon_textures','weapon', 'weapon_slug', 'asset_id'),
                ('arrow_assets','arrow','slug','texture_asset_id'),
                ('monster_textures','monster','monster_slug','asset_id'),
            )
            for table, kind, owner, image_column in legacy_queries:
                if table not in tables or not variant['published_id']:
                    continue
                for r in db.execute(f"SELECT DISTINCT {owner} FROM {table} t WHERE {image_column}=? AND NOT EXISTS (SELECT 1 FROM texture_atlas_bindings b WHERE b.consumer_type=? AND b.consumer_id=t.{owner}) ORDER BY {owner}", (variant['published_id'],kind)):
                    consumers.append({'consumer_type':kind+'_direct_id','consumer_id':r[0],'revision':0})
                    blockers.append(f'{kind}:{r[0]} uses the raw Image ID; bind to the shared atlas first.')
            if db.execute('SELECT 1 FROM texture_atlas_replacements WHERE variant_id=?', (vid,)).fetchone():
                blockers.append('A source replacement is already staged; resolve it in the existing publication workflow first.')
            options = [dict(r) for r in db.execute('''SELECT consumer_type,consumer_id FROM texture_atlas_consumer_options o
                WHERE variant_id=? AND NOT EXISTS (SELECT 1 FROM texture_atlas_bindings b
                WHERE b.consumer_type=o.consumer_type AND b.consumer_id=o.consumer_id AND b.variant_id=o.variant_id)
                ORDER BY consumer_type,consumer_id''', (vid,))]
        estate = self.registry.root / '.control-center/game1_real_estate.db'
        if estate.is_file() and variant['published_id']:
            with connect_sqlite(estate) as db:
                for row in db.execute('SELECT slug,textures_json FROM real_estate ORDER BY slug'):
                    for part, texture in sorted(json.loads(row['textures_json'] or '{}').items()):
                        key = row['slug']+':'+part
                        if isinstance(texture,dict) and str(texture.get('assetId') or '') == variant['published_id'] and not self.registry.binding('real_estate',key):
                            consumers.append({'consumer_type':'real_estate_direct_id','consumer_id':key,'revision':0})
                            blockers.append(f'Real Estate {key} uses the raw Image ID; bind to the shared atlas first.')
        npc_db = self.registry.root / '.control-center/game1_npcs.db'
        if npc_db.is_file() and variant['published_id']:
            with connect_sqlite(npc_db) as db:
                if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='monster_textures'").fetchone():
                    for row in db.execute('SELECT DISTINCT monster_slug FROM monster_textures WHERE asset_id=? ORDER BY monster_slug',(variant['published_id'],)):
                        if not self.registry.binding('npc',row[0]):
                            consumers.append({'consumer_type':'npc_direct_id','consumer_id':row[0],'revision':0})
                            blockers.append(f'NPC {row[0]} uses the raw Image ID; bind to the shared atlas first.')
        if any(c['consumer_type']=='interface' for c in consumers) or variant['atlas_key'].startswith('interface_'):
            blockers.append('Interface atlases have a separate immutable sprite-map contract; use Interface → Icons.')
        if not variant['current']:
            blockers.append('Publish the initial atlas first; this operation requires a current Image ID.')
        if not self._source(variant, variant['published_sha256']):
            blockers.append('Current published source missing or checksum mismatch; restore source before replacing.')
        return consumers, options, blockers

    def overview(self, variant_id):
        v = self._current(variant_id)
        consumers, options, blockers = self._impact(v)
        with self.registry.connect() as db:
            rows = [dict(r) for r in db.execute('SELECT * FROM texture_atlas_publications WHERE variant_id=? ORDER BY id DESC', (variant_id,))]
        for row in rows:
            row['active'] = row['image_asset_id']==v['published_id'] and row['sha256']==v['published_sha256']
            row['available'] = bool(self._source(v, row['sha256'])) and str(row['image_asset_id']).isdigit() and row['moderation_state'].lower() not in ('rejected','blocked')
        if v['published_id'] and not any(r['active'] for r in rows):
            rows.insert(0, {'id':0, 'image_asset_id':v['published_id'], 'sha256':v['published_sha256'],
                            'published_at':v['published_at'], 'operation_path':'indexed:active',
                            'moderation_state':v['moderation_state'], 'active':True,
                            'available':bool(self._source(v,v['published_sha256']))})
        current = self._source(v, v['published_sha256'])
        return {'variant':v,'consumers':consumers,'attachedConsumers':options,'blockers':blockers,
                'history':rows,'oldPreview':image_preview(current) if current else ''}

    def review(self, variant_id, payload):
        info = self.overview(variant_id)
        v = info['variant']
        publication_id = payload.get('publicationId')
        if publication_id is not None:
            if type(publication_id) is not int or publication_id <= 0:
                raise ValueError('invalid publication ID')
            row = next((r for r in info['history'] if r['id']==publication_id), None)
            if not row or not row['available']:
                raise ValueError('historical publication is unavailable (source missing or rejected)')
            path = self._source(v,row['sha256'])
            with self.registry.connect() as db:
                if db.execute('SELECT 1 FROM texture_atlas_variants WHERE published_id=? AND id<>? AND retired_at IS NULL', (row['image_asset_id'],variant_id)).fetchone():
                    info['blockers'].append('Historical Image ID is active under another atlas identity.')
            if row['active']:
                info['blockers'].append('This publication is already active.')
        else:
            path = Path(str(payload.get('sourcePath') or '')).expanduser().resolve()
            if not path.is_file() or path.suffix.lower() not in ('.png','.jpg','.jpeg') or path.stat().st_size>64*1024*1024:
                raise ValueError('Choose a PNG/JPEG atlas up to 64 MB.')
        with Image.open(path) as image:
            size = image.size
            fmt = image.format
            image.verify()
        if size != (v['width'],v['height']):
            info['blockers'].append(f'Dimensions changed: {v["resolution"]} → {size[0]}x{size[1]}. Replacement blocked.')
        expected = 'PNG' if v['filename'].lower().endswith('.png') else 'JPEG'
        if fmt != expected:
            info['blockers'].append(f'Use {expected} to preserve the atlas native format.')
        sha = digest(path)
        if publication_id is None:
            with self.registry.connect() as db:
                if db.execute("SELECT 1 FROM texture_atlas_variants WHERE id<>? AND retired_at IS NULL AND published_id IS NOT NULL AND source_sha256=? AND published_sha256=?",(variant_id,sha,sha)).fetchone():
                    info['blockers'].append('Selected bytes already belong to another active published atlas; use its shared binding instead.')
        if publication_id is None and sha == v['published_sha256']:
            info['blockers'].append('Selected image is identical to current publication.')
        identity = [v['id'],v['published_id'],v['published_sha256'],info['consumers'],info['attachedConsumers'],publication_id,sha,str(path),info['blockers']]
        token = hashlib.sha256(json.dumps(identity,sort_keys=True,ensure_ascii=False).encode()).hexdigest()
        return {**info,'sourcePath':str(path),'publicationId':publication_id,'newPreview':image_preview(path),
                'newResolution':f'{size[0]}x{size[1]}','sha256':sha,'token':token,'valid':not info['blockers']}

    def commit(self, variant_id, payload, credentials):
        if payload.get('approveReplacement') is not True:
            raise ValueError('Explicit approval of all affected consumers required.')
        with _UPLOAD_LOCK:
            review = self.review(variant_id,payload)
            if not review['valid'] or review['token'] != payload.get('token'):
                raise ValueError('Replacement blocked or review changed; refresh preview. ' + ' '.join(review['blockers']))
            v = review['variant']
            source = Path(review['sourcePath'])
            # Preserve the active bytes even if an old imported source was not
            # stored in the canonical revision directory.
            current = self._source(v,v['published_sha256'])
            folder = self.registry.root / 'assets/source/texture-atlases' / v['atlas_key'] / v['resolution']
            archive = folder / 'revisions' / v['published_sha256'] / v['filename']
            if current != (folder / v['filename']).resolve() and current.parent != archive.parent.resolve():
                archive.parent.mkdir(parents=True,exist_ok=True)
                if not archive.exists():
                    shutil.copy2(current,archive)
                if digest(archive)!=v['published_sha256']:
                    raise ValueError('Current archive checksum conflict.')
            if review['publicationId'] is not None:
                row = next(r for r in review['history'] if r['id']==review['publicationId'])
                alpha = image_metadata(source, {'width':v['width'],'height':v['height']})
                if digest(source)!=review['sha256']:
                    raise ValueError('Historical source changed; review again.')
                with self.registry.connect() as db:
                    self.registry._activate_publication(db,v,source.relative_to(self.registry.root).as_posix(),row['sha256'],int(alpha),
                        row['image_asset_id'],f'restore:publication:{row["id"]}',row['moderation_state'],time.time(),replacing=True)
                return self.registry.get_variant(variant_id)
            with tempfile.TemporaryDirectory(prefix='game1-atlas-republish-') as tmp:
                candidate = Path(tmp)/v['filename']
                shutil.copy2(source,candidate)
                if digest(candidate)!=review['sha256']:
                    raise ValueError('Selected source changed; review again.')
                domain = 'character' if variant_id in self.registry.character_variant_ids() else 'location'
                # Validate credentials BEFORE staging, so a failed preflight
                # does not leave an otherwise valid revision locked by a draft.
                creds = credentials()
                if not all(creds.get(k) for k in ('apiKey','creatorType','creatorId')):
                    raise ValueError('Open Cloud credentials required.')
                staged = self.registry.register_file(str(candidate),domain=domain)
                if staged['id']!=variant_id:
                    raise ValueError('Atlas identity changed; refusing publication.')
                return self.registry.ensure_published(variant_id,creds,'game1 atlas republish')
