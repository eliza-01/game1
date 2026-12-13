"""M747: immutable WAV content, logical sound variants and creator-scoped publications."""
from __future__ import annotations

import base64
import binascii
from contextlib import nullcontext
import hashlib
import io
import json
import math
import re
import threading
import time
import wave
from pathlib import Path, PureWindowsPath

from sqlite_connection import connect
import opencloud_assets as cloud
from services.sound_wav import normalize_wav
from services.asset_permissions import AssetPermissions

EVENTS = ('step', 'attack', 'hit', 'damage', 'death', 'fall', 'land', 'idle', 'combatidle', 'aggro', 'spawn', 'music', 'ambient', 'wind', 'dawn', 'nightfall', 'jump', 'equip', 'voice', 'release', 'waterenter', 'waterexit', 'swim', 'unequip')
DEFAULTS = {event: (1.0, 100) for event in EVENTS}  # M751: neutral gain, linear range in studs
MAX_BYTES = 20 * 1024 * 1024
TOKEN = re.compile(r'[a-z0-9]+(?:_[a-z0-9]+)*\Z')
SHA = re.compile(r'[a-f0-9]{64}\Z')


def inspect_wav(raw):
    if not 0 < len(raw) <= MAX_BYTES:
        raise ValueError('WAV must be 1 byte to 20 MiB')
    try:
        with wave.open(io.BytesIO(raw), 'rb') as w:
            channels, width, rate, frames = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
            if channels != 1 or width != 2 or not 8000 <= rate <= 48000 or not 0 < frames <= rate * 60:
                raise ValueError('Use mono PCM 16-bit WAV, 8–48 kHz, up to 60 seconds')
            if len(w.readframes(frames)) != frames * width * channels:
                raise ValueError('Truncated WAV data')
    except (wave.Error, EOFError, OSError) as exc:
        raise ValueError('Invalid PCM WAV') from exc
    return rate, frames / rate


def profile(data, event):
    if not isinstance(data, dict):
        raise ValueError("Invalid playback profile")
    volume, distance = DEFAULTS[event]
    result = {}
    for key, default, lo, hi in [('volume', volume, 0, 1), ('distance', distance, 1, 300), ('pitch', 5, 0, 20)]:
        n = float(data.get(key, default))
        if not math.isfinite(n) or not lo <= n <= hi:
            raise ValueError(f'{key} must be {lo}–{hi}')
        result[key] = n
    return result


def tags(data, event):
    extra = data.get('events', [])
    if not isinstance(extra, list) or any(x not in EVENTS for x in extra):
        raise ValueError('Invalid sound event tags')
    return sorted(set(extra) | {event})


def moderation_key(row):
    return re.sub(r'[^a-z]', '', str(row.get('moderation') or '').lower())


def publication_approved(row):
    return (row.get('state') == 'published' and moderation_key(row) in ('approved', 'moderationstateapproved')
            and str(row.get('asset_id') or '').isdigit() and int(row['asset_id']) > 0)


def publication_terminal(row):
    return (publication_approved(row) or row.get('state') == 'failed' or
            (row.get('state') == 'published' and moderation_key(row) in
             ('rejected', 'moderationstaterejected', 'blocked', 'moderationstateblocked')))


def replacement_allowed(publications):
    # Never abandon an in-flight or ambiguous publication. A definitive failure may be replaced.
    return all(publication_terminal(dict(row)) for row in publications)


class SoundCatalog:
    def __init__(self, root, animations, subjects=None):
        self.root = Path(root)
        self.animations = animations
        self.subjects = subjects
        self.db = self.root / '.control-center' / 'game1_sounds.db'
        self.db.parent.mkdir(parents=True, exist_ok=True)
        self.content = self.root / 'assets' / 'sounds' / 'content'
        self.lock = threading.RLock()
        self.publication_lock = threading.Lock()
        with connect(self.db) as c:
            c.executescript('''
                CREATE TABLE IF NOT EXISTS sound_content (sha TEXT PRIMARY KEY, rate INTEGER NOT NULL, duration REAL NOT NULL);
                CREATE TABLE IF NOT EXISTS sound_variants (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL, name TEXT NOT NULL,
                    event TEXT NOT NULL, variant INTEGER NOT NULL, sha TEXT NOT NULL,
                    filename TEXT NOT NULL UNIQUE, events TEXT NOT NULL, profile TEXT NOT NULL,
                    UNIQUE(owner,name,event,variant), FOREIGN KEY(sha) REFERENCES sound_content(sha));
                CREATE TABLE IF NOT EXISTS sound_publications (
                    sha TEXT NOT NULL, creator TEXT NOT NULL, state TEXT NOT NULL,
                    operation TEXT NOT NULL DEFAULT '', asset_id TEXT NOT NULL DEFAULT '',
                    moderation TEXT NOT NULL DEFAULT '', error TEXT NOT NULL DEFAULT '', updated REAL NOT NULL,
                    PRIMARY KEY(sha,creator));
                CREATE TABLE IF NOT EXISTS sound_variant_revisions (
                    revision INTEGER PRIMARY KEY AUTOINCREMENT, variant_id INTEGER NOT NULL, sha TEXT NOT NULL,
                    FOREIGN KEY(variant_id) REFERENCES sound_variants(id), FOREIGN KEY(sha) REFERENCES sound_content(sha));
                CREATE INDEX IF NOT EXISTS sound_variants_sha ON sound_variants(sha);
                CREATE INDEX IF NOT EXISTS sound_variant_revisions_variant ON sound_variant_revisions(variant_id, revision);
            ''')

        # Refuse to start a mixed pre-/post-migration catalog. The offline
        # migration owns old names; runtime and authoring do not accept aliases.
        with connect(self.db) as c:
            for row in c.execute('SELECT filename,event,events FROM sound_variants'):
                if row['event'] not in EVENTS or any(e not in EVENTS for e in json.loads(row['events'])):
                    raise ValueError('Obsolete sound event in '+row['filename']+'; run M814 migration before starting Control Center')
        self.permissions = AssetPermissions(self)

    def monsters(self):
        # Read the same registered bindings as Animations, not a second species registry.
        rows = self.animations.snapshot().get('monsters', [])
        # Source folder identities are aliases only when explicitly registered by Animations.
        manifest = self.root / 'assets/manifests/monster-animations.json'
        profiles = json.loads(manifest.read_text(encoding='utf-8')).get('profiles', []) if manifest.exists() else []
        roots = {r['monster_slug']: PureWindowsPath(str(r.get('scan_root') or '')) for r in profiles}
        result = []
        for r in rows:
            slug = r['slug']; clips = self.animations.list_for_monster(slug)
            if not clips: continue
            root = roots.get(slug, PureWindowsPath(''))
            source = (root.parent.name if root.name.lower() == 'animations' else root.name).lower()
            alias = source if re.fullmatch(re.escape(slug) + r'_\d+', source) else slug
            result.append(dict(slug=slug, name=r['name_en'], clips=len(clips), filePrefix=alias))
        # Never let an inferred source alias shadow another registered entity.
        for r in result:
            if any(other is not r and r['filePrefix'] in (other['slug'],other['filePrefix']) for other in result):
                r['filePrefix'] = r['slug']
        return result

    def owners(self, monsters=None, subject_entries=None):
        monsters = self.monsters() if monsters is None else monsters
        extra = [owner for owner, _ in (subject_entries if subject_entries is not None else self.subjects.entries())] if self.subjects else []
        return [dict(r, subjectType='monsters', subjectId=r['slug']) for r in monsters] + extra

    @staticmethod
    def source_owner(stem, monsters):
        stem = re.sub(r'[^a-z0-9]+','_',str(stem).lower().removesuffix('.wav')).strip('_')
        identities = sorted(((prefix,r['slug']) for r in monsters for prefix in {r['slug'],r['filePrefix']}), key=lambda x:-len(x[0]))
        for prefix, slug in identities:
            if stem == prefix or stem.startswith(prefix+'_'):
                tail = stem[len(prefix):].lstrip('_')
                # A numbered source identity is not interchangeable with another variant.
                if re.match(r'^\d+(?:_|$)',tail):
                    raise ValueError(f'Unregistered monster identity in filename: {stem}')
                return slug,prefix
        return '', ''

    def identity(self, owner, name, event, source=''):
        monsters = self.owners() if owner else []
        selected = next((r for r in monsters if r['slug']==owner),None)
        if owner and selected is None: raise ValueError('Choose an actor with registered animations')
        if owner and source:
            detected,_ = self.source_owner(source,monsters)
            if detected and detected != owner:
                raise ValueError(f'Filename belongs to {detected}, not {owner}. Select the correct monster.')
        if (not name and not owner) or (name and (not TOKEN.fullmatch(name) or len(name)>64)) or event not in EVENTS:
            raise ValueError('Use lowercase snake_case sound name and a valid event')
        if owner and name:
            detected,prefix = self.source_owner(name,monsters)
            if detected and detected!=owner: raise ValueError(f'Sound name belongs to {detected}, not {owner}')
            if detected: name = name[len(prefix):].lstrip('_')
        return (selected['filePrefix'] if selected else ''),name

    @staticmethod
    def filename(prefix,name,event,variant):
        return '_'.join(filter(None,(prefix,name,event,f'{variant:02d}'))) + '.wav'

    @staticmethod
    def creator(config):
        kind, ident = str(config.get('creatorType','')).lower(), str(config.get('creatorId',''))
        return f'{kind}:{ident}' if kind in ('user','group') and ident.isdigit() and int(ident)>0 else ''

    def path(self, sha):
        if not SHA.fullmatch(sha):
            raise ValueError('Invalid content identity')
        return self.content / f'{sha}.wav'

    def snapshot(self, config, subject_entries=None):
        with self.lock, connect(self.db) as c:
            c.execute("BEGIN")
            rows = c.execute('''SELECT v.*, b.rate,b.duration,p.state,p.operation,p.asset_id,p.moderation,p.error
                FROM sound_variants v JOIN sound_content b ON b.sha=v.sha
                LEFT JOIN sound_publications p ON p.sha=v.sha AND p.creator=?
                ORDER BY v.owner,v.name,v.event,v.variant''', (self.creator(config),)).fetchall()
            blocked = {r['sha'] for r in c.execute("""SELECT p.* FROM sound_publications p
                WHERE EXISTS (SELECT 1 FROM sound_variants v WHERE v.sha=p.sha)""") if not publication_terminal(dict(r))}
            previous = {}
            for row in c.execute("""SELECT h.variant_id,p.sha,p.state,p.asset_id,p.moderation,b.duration
                FROM sound_variant_revisions h JOIN sound_publications p ON p.sha=h.sha AND p.creator=?
                JOIN sound_content b ON b.sha=h.sha ORDER BY h.revision DESC""", (self.creator(config),)):
                r = dict(row)
                if publication_approved(r): previous.setdefault(r.pop('variant_id'),r)
        items = []
        for row in rows:
            r = dict(row)
            r['events'] = json.loads(r['events']); r['profile'] = json.loads(r['profile'])
            r['state'] = r['state'] or 'registered'
            r['replaceable'] = r['sha'] not in blocked
            if r['id'] in previous: r['previousApproved'] = previous[r['id']]
            r['group'] = ':'.join((r['owner'], r['name'], r['event']))
            r['sourceAvailable'] = self.path(r['sha']).is_file()
            items.append(r)
        monsters = self.monsters()
        return {'items':items,'monsters':monsters,'owners':self.owners(monsters, subject_entries),'events':list(EVENTS), 'defaults':DEFAULTS,
                'publication':{k:config.get(k) for k in ('configured','creatorType','creatorId')}}

    def _prepare_registration(self, data):
        owner = str(data.get('owner',''))
        name, event = str(data.get('name','')), str(data.get('event',''))
        prefix,name = self.identity(owner,name,event,data.get('sourceFilename',''))
        encoded = data.get('wav','')
        if not isinstance(encoded,str) or len(encoded)>((MAX_BYTES+2)//3)*4:
            raise ValueError('WAV request too large')
        try: raw = base64.b64decode(encoded,validate=True)
        except (ValueError,binascii.Error) as exc: raise ValueError('Invalid WAV encoding') from exc
        raw, conversion = normalize_wav(raw)
        rate,duration = inspect_wav(raw)
        sha = hashlib.sha256(raw).hexdigest()
        events, settings = tags(data,event), profile(data.get('profile',{}),event)
        replacement = data.get('replace')
        if replacement is not None and (not isinstance(replacement, dict)
                or type(replacement.get('id')) is not int or replacement['id'] <= 0
                or not isinstance(replacement.get('sha'), str) or not SHA.fullmatch(replacement['sha'])):
            raise ValueError('Replacement requires the existing sound ID and SHA256')
        return owner,name,event,prefix,raw,conversion,rate,duration,sha,events,settings,replacement,data.get('variant')

    def _register_prepared(self, c, prepared, created=None):
        owner,name,event,prefix,raw,conversion,rate,duration,sha,events,settings,replacement,variant = prepared
        if replacement is not None and variant in ('', None):
            raise ValueError('Replacement requires an explicit variant')
        if variant in ('',None):
            used = {r[0] for r in c.execute('SELECT variant FROM sound_variants WHERE owner=? AND name=? AND event=?',(owner,name,event))}
            variant = next((i for i in range(1,1000) if i not in used),0)
        if isinstance(variant,bool) or not re.fullmatch(r'[0-9]{1,3}',str(variant)) or not 1<=int(variant)<=999:
            raise ValueError('Variant must be 01–999')
        variant = int(variant)
        filename = self.filename(prefix,name,event,variant)
        existing = c.execute('SELECT id,sha,filename FROM sound_variants WHERE owner=? AND name=? AND event=? AND variant=?',(owner,name,event,variant)).fetchone()
        if replacement is not None:
            if not existing or existing['id'] != replacement['id'] or existing['sha'] != replacement['sha']:
                raise ValueError('Sound changed since selection; refresh the library and confirm again')
            if not replacement_allowed(c.execute('SELECT * FROM sound_publications WHERE sha=?', (existing['sha'],))):
                raise ValueError('Publication is still pending or uncertain; resolve the existing publication before replacing')
        if existing:
            if existing['sha'] == sha: return {'id':existing['id'],'filename':existing['filename'],'existing':True,'conversion':conversion}
            if replacement is None:
                raise ValueError('Variant already registered; confirm replacement or choose another variant')
        if not existing and c.execute('SELECT id FROM sound_variants WHERE filename=?',(filename,)).fetchone():
            raise ValueError('Filename belongs to another sound; choose another name or variant')
        dest = self.path(sha)
        dest.parent.mkdir(parents=True,exist_ok=True)
        if dest.exists():
            if hashlib.sha256(dest.read_bytes()).hexdigest()!=sha: raise ValueError('Stored WAV hash mismatch')
        else:
            tmp=dest.with_suffix('.tmp')
            try:
                tmp.write_bytes(raw); tmp.replace(dest)
            finally:
                tmp.unlink(missing_ok=True)
            if created is not None and not c.execute('SELECT 1 FROM sound_content WHERE sha=?',(sha,)).fetchone():
                created.append(dest)
        c.execute('INSERT OR IGNORE INTO sound_content VALUES (?,?,?)',(sha,rate,duration))
        if existing:
            # Preserve the previous approved publication for each creator until the new WAV is approved.
            c.execute('INSERT INTO sound_variant_revisions(variant_id,sha) VALUES (?,?)', (existing['id'],existing['sha']))
            c.execute('UPDATE sound_variants SET sha=? WHERE id=?', (sha,existing['id']))
            return {'id':existing['id'],'filename':existing['filename'],'replaced':True,'existing':False,'conversion':conversion}
        cur=c.execute('INSERT INTO sound_variants(owner,name,event,variant,sha,filename,events,profile) VALUES (?,?,?,?,?,?,?,?)',
                      (owner,name,event,variant,sha,filename,json.dumps(events),json.dumps(settings)))
        return {'id':cur.lastrowid,'filename':filename,'existing':False,'conversion':conversion}

    def register(self, data):
        prepared = self._prepare_registration(data)
        # Same lock order as publication: never change a source while it is being submitted.
        with (self.publication_lock if prepared[-2] is not None else nullcontext()), self.lock, connect(self.db) as c:
            c.execute('BEGIN IMMEDIATE')
            return self._register_prepared(c, prepared)

    def register_batch(self, data):
        """One group, explicit numbered source variants, one SQLite transaction.

        Keep the existing transport size budget; no publication is triggered.
        """
        files = data.get('files')
        if not isinstance(files,list) or not 2 <= len(files) <= 999:
            raise ValueError('Select 2–999 WAV variants from one group')
        shared = {key:data[key] for key in ('owner','name','event','events','profile') if key in data}
        if not isinstance(shared.get('name',''),str) or not isinstance(shared.get('event',''),str):
            raise ValueError('Invalid sound group')
        prefix,name = self.identity(str(shared.get('owner','')),shared.get('name',''),shared.get('event',''))
        stems = {'_'.join(filter(None,(prefix,name,shared['event']))), '_'.join(filter(None,(name,shared['event'])))}
        group, seen, size = None, set(), 0
        entries = []
        for item in files:
            if not isinstance(item,dict): raise ValueError('Invalid WAV variant')
            filename = item.get('sourceFilename','')
            match = re.fullmatch(r'([a-z0-9]+(?:_[a-z0-9]+)*)_([0-9]{2,3})\.wav',filename) if isinstance(filename,str) else None
            if not match or not 1 <= int(match[2]) <= 999 or match[1] not in stems or (group is not None and match[1]!=group):
                raise ValueError('All WAV filenames must share one canonical group and differ only by variant number (01–999)')
            group, variant = match[1], int(match[2])
            if variant in seen: raise ValueError('Duplicate WAV variant: '+filename)
            seen.add(variant)
            encoded = item.get('wav')
            if not isinstance(encoded,str): raise ValueError('Invalid WAV encoding: '+filename)
            size += len(encoded)*3//4 - (len(encoded)-len(encoded.rstrip('=')))
            if size > MAX_BYTES: raise ValueError('Combined WAV size must be at most 20 MiB')
            entries.append(dict(shared,sourceFilename=filename,variant=variant,wav=encoded,replace=item.get('replace')))
        prepared = []
        for entry in entries:
            try: prepared.append(self._prepare_registration(entry))
            except (ValueError,TypeError,OSError) as exc: raise ValueError(entry['sourceFilename']+': '+str(exc)) from exc
        # All files are decoded and validated before mutation; publication and replacement CAS stay serialized.
        created = []
        with (self.publication_lock if any(p[-2] is not None for p in prepared) else nullcontext()), self.lock:
            try:
                with connect(self.db) as c:
                    c.execute('BEGIN IMMEDIATE')
                    result = []
                    for entry, value in zip(entries,prepared):
                        try: result.append(self._register_prepared(c,value,created))
                        except (ValueError,TypeError,OSError) as exc: raise ValueError(entry['sourceFilename']+': '+str(exc)) from exc
            except Exception:
                for path in created: path.unlink(missing_ok=True)
                raise
        return {'items':result}

    def row(self, ident):
        with connect(self.db) as c:
            row=c.execute('SELECT * FROM sound_variants WHERE id=?',(int(ident),)).fetchone()
        if row is None: raise ValueError('Sound not found')
        return dict(row)

    def save(self,data):
        r=self.row(data['id'])
        with self.lock,connect(self.db) as c:
            c.execute('UPDATE sound_variants SET events=?,profile=? WHERE id=?',
                      (json.dumps(tags(data,r['event'])),json.dumps(profile(data.get('profile',{}),r['event'])),r['id']))
        return {'id':r['id']}

    def reassign(self,data):
        """Change logical ownership only; content and creator publications remain immutable."""
        with self.lock,connect(self.db) as c:
            c.execute('BEGIN IMMEDIATE')
            r=self.row(data['id'])
            owner=str(data.get('owner','')); name=str(data.get('name',r['name']))
            prefix,name=self.identity(owner,name,r['event'])
            variant=data.get('variant',r['variant'])
            if not re.fullmatch(r'[0-9]{1,3}',str(variant)) or not 1<=int(variant)<=999:
                raise ValueError('Variant must be 01–999')
            variant=int(variant); filename=self.filename(prefix,name,r['event'],variant)
            if c.execute('SELECT id FROM sound_variants WHERE id<>? AND (filename=? OR (owner=? AND name=? AND event=? AND variant=?))',
                         (r['id'],filename,owner,name,r['event'],variant)).fetchone():
                raise ValueError('Target variant already exists; choose another number')
            c.execute('UPDATE sound_variants SET owner=?,name=?,variant=?,filename=? WHERE id=?',(owner,name,variant,filename,r['id']))
            return dict(id=r['id'],filename=filename,owner=owner,event=r['event'])

    def preview(self,ident):
        r=self.row(ident); raw=self.path(r['sha']).read_bytes()
        if hashlib.sha256(raw).hexdigest()!=r['sha']: raise ValueError('Stored WAV hash mismatch')
        return {'wav':base64.b64encode(raw).decode('ascii'),'filename':r['filename']}

    def replaceable(self, sha):
        with self.lock, connect(self.db) as c:
            return replacement_allowed(c.execute('SELECT * FROM sound_publications WHERE sha=?', (sha,)))

    def _publication(self,sha,creator):
        with connect(self.db) as c:
            r=c.execute('SELECT * FROM sound_publications WHERE sha=? AND creator=?',(sha,creator)).fetchone()
        return dict(r) if r else None

    def _set(self,sha,creator,**values):
        r=self._publication(sha,creator) or dict(state='registered',operation='',asset_id='',moderation='',error='')
        r.update(values)
        with connect(self.db) as c:
            c.execute('INSERT OR REPLACE INTO sound_publications VALUES (?,?,?,?,?,?,?,?)',
                      (sha,creator,r['state'],r['operation'],r['asset_id'],r['moderation'],r['error'],time.time()))
        return self._publication(sha,creator)

    def publish(self,ident,credentials,action):
        creator=self.creator(credentials); key=credentials['apiKey']
        if not creator or not key: raise ValueError('Configure Open Cloud publication')
        # Serialize submissions, including aliases. Never resubmit an ambiguous create.
        with self.publication_lock:
            r=self.row(ident); sha=r['sha']
            p=self._publication(sha,creator)
            if action=='publish' and p is None:
                path=self.path(sha)
                if hashlib.sha256(path.read_bytes()).hexdigest()!=sha: raise ValueError('Stored WAV hash mismatch')
                self._set(sha,creator,state='submitting')
                try:
                    operation=cloud.create_audio_asset(path,display_name=Path(r['filename']).stem[:50],
                        description='game1 sound: '+r['filename'],creator_type=credentials['creatorType'],creator_id=credentials['creatorId'],api_key=key)
                except Exception as exc:
                    return self._set(sha,creator,state='uncertain',error=str(exc))
                return self._set(sha,creator,state='pending',operation=operation,error='')
            if p is None: raise ValueError('Publish this sound first')
            if action=='publish': return p
            if p['asset_id']:
                result=cloud.get_asset(p['asset_id'],api_key=key)
                moderation=(result.get('moderationResult') or {}).get('moderationState') or p['moderation']
                return self._set(sha,creator,state='published',moderation=moderation,error='')
            if not p['operation']: raise ValueError('Create result uncertain; check Creator Dashboard before retrying')
            result=cloud.get_operation(p['operation'],api_key=key)
            if result.get('done') is not True: return p
            if result.get('error'): return self._set(sha,creator,state='failed',error=json.dumps(result['error']))
            response=result.get('response') or {}; asset=str(response.get('assetId') or '')
            if not asset.isdigit() or int(asset)<=0: return self._set(sha,creator,state='uncertain',error='Operation completed without Audio ID')
            return self._set(sha,creator,state='published',asset_id=asset,moderation=(response.get('moderationResult') or {}).get('moderationState') or '',error='')
