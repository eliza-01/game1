"""M748: independent sound cues; logical references resolved at export, never combat timing."""
from __future__ import annotations

import json
import math
import re
import uuid
from pathlib import Path
from services.sound_catalog import publication_approved
from services import sound_run_bindings
from weapon_store import WEAPON_TYPES

OVERRIDE_WEAPONS = ("hands", *WEAPON_TYPES)
OVERRIDE_EVENTS = ("attack", "release")


TIMED = ('step', 'attack', 'death', 'fall', 'idle', 'combatidle')
ACTOR_TIMED = TIMED + ('jump', 'land', 'voice', 'release', 'swim')
GAMEPLAY = ('hit', 'damage', 'land', 'aggro', 'spawn')
MAX_MARKERS = 32


def atomic_text(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_text(encoding='utf-8') == text:
        return
    temp = path.with_suffix(path.suffix + '.tmp')
    temp.write_text(text, encoding='utf-8')
    temp.replace(path)


def effective_publication(row):
    if publication_approved(row): return row
    previous = row.get('previousApproved')
    if previous and publication_approved(previous): return dict(row, **previous)
    return row


def approved(row):
    return publication_approved(effective_publication(row))


def runtime_variants(rows, gain=1, fixed_pitch=False):
    return [dict(assetId=str(r['asset_id']), key=r['filename'],
        volume=min(1,r['profile']['volume']*gain), distance=r['profile']['distance'],
        pitch=0 if fixed_pitch else r['profile']['pitch'], duration=r['duration'])
        for r in map(effective_publication, rows) if publication_approved(r)]


class SoundTimelines:
    def __init__(self, root, catalog, monsters, timelines, config, native_layers=None):
        self.root = Path(root)
        self.catalog, self.monsters, self.timelines, self.config = catalog, monsters, timelines, config
        self.path = self.root / 'assets/manifests/sound-timelines.json'
        self.runtime_path = self.root / 'src/shared/audio/SoundCueData.luau'
        self.lock = catalog.lock
        self.native_layers = native_layers
        self.native_run_warning = None

    def load(self):
        if not self.path.exists():
            return {'schemaVersion': 1, 'project': 'game1', 'clips': {}, 'events': {}}
        data = json.loads(self.path.read_text(encoding='utf-8'))
        if data.get('schemaVersion') != 1 or data.get('project') != 'game1' or not all(isinstance(data.get(k), dict) for k in ('clips','events')):
            raise ValueError('Invalid sound timeline manifest')
        for key, clip in data['clips'].items():
            if any(m.get('event') in ('equip','unequip','weaponswitch') for m in clip['markers']):
                raise ValueError(key+': equipment events belong to Gameplay Equipment, not Timelines')
        for key, events in data['events'].items():
            if set(events) & {'equip','unequip','weaponswitch'}:
                raise ValueError(key+': equipment events belong to Gameplay Equipment')
        return data

    def context(self):
        subject_entries = list(self.catalog.subjects.entries()) if self.catalog.subjects else []
        snapshot = self.catalog.snapshot(self.config(), subject_entries)
        rows = {}
        for monster in self.monsters.list():
            slug = monster['slug']
            for clip in self.catalog.animations.list_for_monster(slug):
                ident = str(clip['clip_id'])
                key = slug + '|' + ident
                rows[key] = dict(key=key, subjectId=slug, subjectType='monsters', subjectName=monster.get('name_en') or slug,
                    modelAssetId=str(monster.get('model_asset_id') or ''), clipId=ident,
                    clipName=clip.get('name') or ident, animationAssetId=str(clip.get('asset_id') or ''),
                    slot=clip.get('slot') or '', variant=clip.get('variant') or 0, looped=bool(clip.get('looped')),
                    animationRevision=str(clip.get('revision') or ''), animationSourceHash=str(clip.get('sha256') or ''))
        if self.catalog.subjects:
            for owner, clips in subject_entries:
                for clip in clips:
                    ident = str(clip['clip_id'])
                    key = owner['slug'] + '|' + ident
                    rows[key] = dict(key=key, owner=owner['slug'], subjectId=owner['subjectId'], subjectType=owner['subjectType'],
                        subjectName=owner['name'], modelAssetId=owner['modelAssetId'], clipId=ident,
                        clipName=clip.get('name') or ident, animationAssetId=str(clip.get('asset_id') or '') if clip.get('status') in ('PUBLISHED','COMMON') and not clip.get('document_only') else '',
                        slot=clip.get('slot') or '', variant=clip.get('variant') or 0, looped=bool(clip.get('looped')),
                        weaponSet=clip.get('weapon_set') or '', scope=clip.get('scope') or '',
                        animationRevision=str(clip.get('revision') or ''), animationSourceHash=str(clip.get('sha256') or ''))
        self.native_run_warning = None
        try:
            if self.native_layers is not None:
                self.native_layers.export_runtime(self.config())
            # Apply on a copy: an invalid native registry must never disable
            # unrelated animation/monster sounds or leave partial alias rows.
            annotated = {key: dict(row) for key, row in rows.items()}
            sound_run_bindings.annotate(self.root, annotated)
            rows = annotated
        except (OSError, ValueError, KeyError, TypeError, RuntimeError) as exc:
            self.native_run_warning = 'Shared Run unavailable: ' + str(exc)
        return snapshot, rows

    @staticmethod
    def candidates(items, owner, event, group, variant):
        return [r for r in items if r['owner'] in ('', owner) and event in r['events']
                and r['group'] == group and (not variant or r['filename'] == variant)]

    def cue(self, raw, owner, allowed, items):
        if not isinstance(raw, dict): raise ValueError('Invalid cue')
        event, group, variant = (str(raw.get(k) or '') for k in ('event','group','variant'))
        if event not in allowed or not self.candidates(items, owner, event, group, variant):
            raise ValueError('Select a sound/group available for this actor and event')
        result = dict(event=event, group=group, variant=variant)
        # Optional per-binding volume multiplier; other profile values remain registry-owned.
        gain = float(raw.get('gain', 1))
        if not math.isfinite(gain) or not 0 <= gain <= 2: raise ValueError('Gain must be 0–2')
        result['gain'] = gain
        return result

    def validate_clip(self, payload, items, rows, allow_unknown=False):
        key = str(payload.get('key') or '')
        row = rows.get(key)
        if row is None: raise ValueError('Unknown registered animation')
        if row.get('runCanonicalKey'): raise ValueError('Use the shared Run timeline for this character')
        duration = float(payload.get('duration') or 0)
        if not math.isfinite(duration) or not (0 < duration <= 600 or allow_unknown and duration == 0): raise ValueError('Enter actual clip duration (0–600 s)')
        raw = payload.get('markers')
        if not isinstance(raw, list) or len(raw)>MAX_MARKERS: raise ValueError('At most 32 sound markers per clip')
        markers, seen = [], set()
        for entry in raw:
            marker = self.cue(entry, row.get('owner',row['subjectId']), TIMED if row['subjectType']=='monsters' else ACTOR_TIMED, items)
            overrides = entry.get('weaponOverrides', {})
            if not isinstance(overrides, dict): raise ValueError('Invalid weapon overrides')
            if overrides:
                if row['subjectType'] != 'characters' or marker['event'] not in OVERRIDE_EVENTS:
                    raise ValueError('Weapon overrides are only available for character attack/release')
                resolved = {}
                for weapon, override in overrides.items():
                    if weapon not in OVERRIDE_WEAPONS or not isinstance(override, dict):
                        raise ValueError('Invalid weapon override')
                    if 'event' in override and override['event'] != marker['event']:
                        raise ValueError('Weapon override event must match marker')
                    cue = self.cue(dict(override, event=marker['event']), row.get('owner',row['subjectId']), OVERRIDE_EVENTS, items)
                    resolved[weapon] = {k:cue[k] for k in ('group','variant','gain')}
                marker['weaponOverrides'] = resolved
            ident = str(entry.get('id') or uuid.uuid4().hex)
            if not re.fullmatch(r'[a-zA-Z0-9_-]{1,64}', ident) or ident in seen: raise ValueError('Duplicate/invalid marker ID')
            seen.add(ident)
            t = float(entry['normalizedTime'])
            if not math.isfinite(t) or not 0 <= t < 1: raise ValueError('Marker must be 0–<100%; place final sounds just before clip end')
            markers.append(dict(marker, id=ident, normalizedTime=t))
        markers.sort(key=lambda m:(m['normalizedTime'],m['id']))
        return key, dict(duration=duration, markers=markers, animationAssetId=row['animationAssetId'],
                         animationRevision=row['animationRevision'], animationSourceHash=row['animationSourceHash'])

    def snapshot(self):
        with self.lock:
            catalog, rows = self.context(); data = self.load()
            bindings, _ = sound_run_bindings.project(data['clips'], rows)
            _, warnings = self.resolve(data, catalog, rows)
            combat = {(r['subjectType'],r['subjectId'],r['clipId']):r for r in self.timelines.snapshot()['items']}
            for row in rows.values():
                attack = combat.get((row['subjectType'],row['subjectId'],row['clipId']), {})
                row['combatEvents'] = attack.get('events', {})
                row['duration'] = row.get('runDuration', attack.get('duration', 0))
            return dict(clips=[r for r in rows.values() if not r.get('runCanonicalKey')], bindings=bindings, events=data['events'],
                timedEvents=TIMED, actorTimedEvents=ACTOR_TIMED, gameplayEvents=GAMEPLAY, warnings=warnings,
                overrideWeapons=OVERRIDE_WEAPONS, overrideEvents=OVERRIDE_EVENTS)

    def save_clip(self, payload):
        with self.lock:
            catalog, rows = self.context(); key, draft = self.validate_clip(payload,catalog['items'],rows)
            data = self.load()
            sound_run_bindings.project(data['clips'], rows)
            row = rows[key]
            if row.get('runMergeReview') and payload.get('confirmRunMerge') is not True:
                raise ValueError('Confirm consolidation of previous weapon Run timelines')
            for alias in row.get('runAliasKeys', []):
                data['clips'].pop(alias, None)
            if draft['markers']: data['clips'][key] = draft
            else: data['clips'].pop(key, None)
            self.commit(data, catalog, rows)
            return self.snapshot()

    def save_events(self, payload):
        with self.lock:
            catalog, rows = self.context(); owner=str(payload.get('owner') or '')
            if owner not in {m['slug'] for m in catalog['monsters']}: raise ValueError('Unknown animated monster')
            raw=payload.get('events')
            if not isinstance(raw,list) or len(raw)>len(GAMEPLAY): raise ValueError('One group per gameplay event')
            events={}
            for entry in raw:
                cue=self.cue(entry,owner,GAMEPLAY,catalog['items'])
                if cue['event'] in events: raise ValueError('Duplicate gameplay event')
                events[cue['event']]=cue
            data=self.load()
            if events: data['events'][owner]=events
            else: data['events'].pop(owner,None)
            self.commit(data,catalog,rows)
            return self.snapshot()

    def reassign(self,payload):
        # A moved sound must not silently disappear from an existing cue or change its pool.
        with self.lock:
            row=self.catalog.row(payload['id']); group=':'.join((row['owner'],row['name'],row['event']))
            data=self.load(); usages=[]
            def uses(cue):
                return cue.get('group')==group and (not cue.get('variant') or cue['variant']==row['filename']) and cue.get('event') in json.loads(row['events'])
            for key,binding in data['clips'].items():
                if any(uses(cue) or any(uses(dict(o,event=cue['event'])) for o in cue.get('weaponOverrides',{}).values())
                       for cue in binding['markers']): usages.append(key)
            for owner,events in data['events'].items():
                if any(uses(cue) for cue in events.values()): usages.append(owner+' gameplay')
            if usages: raise ValueError('Sound is used in: '+', '.join(usages)+'. Remove/reassign these bindings first.')
            return self.catalog.reassign(payload)

    def variants(self, cue, owner, items):
        return runtime_variants(self.candidates(items,owner,cue['event'],cue['group'],cue.get('variant','')),cue.get('gain',1))

    def resolve(self,data,catalog,rows):
        items=catalog['items']; result={}
        bindings, warnings = sound_run_bindings.project(data['clips'], rows, runtime=True)
        if self.native_run_warning: warnings.append(self.native_run_warning)
        def resolve_cue(cue,owner,label):
            variants=self.variants(cue,owner,items)
            if not variants: warnings.append(label+': no approved compatible sound')
            return variants
        for key, binding in bindings.items():
            row=rows.get(key)
            if not row or not row['animationAssetId'].isdigit() or int(row['animationAssetId'])<=0:
                warnings.append(key+': animation missing/unpublished'); continue
            if any(binding.get(k) != row[k] for k in ('animationAssetId','animationRevision','animationSourceHash')):
                warnings.append(key+': animation changed; review and save sound timeline'); continue
            owner=row.get('owner',row['subjectId']); actor=result.setdefault(owner,dict(clips={},events={},radius=0))
            if row['subjectType']!='monsters': actor['subjectType']=row['subjectType']
            asset=row['animationAssetId']; markers=[]
            for marker in binding['markers']:
                variants=resolve_cue(marker,owner,key+' '+marker['id'])
                overrides = {}
                if row['subjectType']=='characters' and marker['event'] in OVERRIDE_EVENTS:
                    for weapon, override in marker.get('weaponOverrides',{}).items():
                        if weapon not in OVERRIDE_WEAPONS: continue
                        ov = dict(override,event=marker['event'])
                        ov_variants = resolve_cue(ov,owner,key+' '+marker['id']+' '+weapon)
                        if ov_variants:
                            overrides[weapon] = dict(event=marker['event'],group=ov['group'],variants=ov_variants)
                if variants or overrides:
                    runtime_marker=dict(time=marker['normalizedTime'], event=marker['event'], group=marker['group'], variants=variants)
                    if overrides: runtime_marker['weaponOverrides'] = overrides
                    # Material overrides use another group's base volumes.
                    # Retain the authored contact gain without applying it twice to fallback variants.
                    if row['slot']=='run' and marker['event']=='step' and marker['group'].startswith(':') and marker.get('gain',1)!=1:
                        runtime_marker['surfaceGain']=marker['gain']
                    markers.append(runtime_marker)
            if not markers: continue
            # A native track has an asset identity, not a binding ID. Reject
            # conflicting timelines for one asset rather than replaying both.
            runtime=dict(slot=row['slot'], markers=markers)
            if any(m.get('weaponOverrides') for m in markers): runtime['hasWeaponOverrides'] = True
            old=actor['clips'].get(asset)
            if old is not None and old!=runtime: raise ValueError('Conflicting sound timelines for reused animation asset: '+key)
            actor['clips'][asset]=runtime
            if row.get('sharedRun') and not row.get('runMergeReview'):
                actor['runAliases'] = {alias:asset for alias in row['runAliasAssets']}
        for owner, events in data['events'].items():
            if owner not in {m['slug'] for m in catalog['monsters']}:
                warnings.append(owner+': monster missing'); continue
            actor=result.setdefault(owner,dict(clips={},events={},radius=0))
            for event,cue in events.items():
                variants=resolve_cue(cue,owner,owner+' '+event)
                if variants: actor['events'][event]=dict(group=cue['group'],variants=variants)
        for owner, actor in list(result.items()):
            if any(alias in actor['clips'] for alias in actor.get('runAliases', {})):
                raise ValueError('Conflicting shared Run animation asset: '+owner)
            clip_variants=[v for c in actor['clips'].values() for m in c['markers']
                           for cue in (m,*m.get('weaponOverrides',{}).values()) for v in cue['variants']]
            variants=list(clip_variants)
            variants += [v for e in actor['events'].values() for v in e['variants']]
            if not variants: del result[owner]; continue
            actor['radius']=max(v['distance'] for v in variants)
            actor['clipRadius']=max((v['distance'] for v in clip_variants), default=0)
        return result,warnings

    def write_runtime(self, resolved):
        payload=json.dumps(resolved,sort_keys=True,separators=(',',':'),allow_nan=False)
        eq='='
        while ']'+eq+']' in payload: eq+='='
        atomic_text(self.runtime_path,'-- Generated from sound-timelines.json and approved Sound Registry publications.\nlocal HttpService = game:GetService("HttpService")\nreturn table.freeze(HttpService:JSONDecode(['+eq+'['+payload+']'+eq+']))\n')

    def commit(self,data,catalog,rows):
        resolved,_=self.resolve(data,catalog,rows)
        atomic_text(self.path,json.dumps(data,ensure_ascii=False,indent=2,sort_keys=True,allow_nan=False)+'\n')
        self.write_runtime(resolved)

    def export(self, *, audio_ids=None):
        with self.lock:
            data=self.load()
            if not data['clips'] and not data['events']:
                self.write_runtime({}); return []
            catalog,rows=self.context(); resolved,warnings=self.resolve(data,catalog,rows)
            self.write_runtime(resolved)
            if audio_ids is not None:
                from services.asset_permissions import collect_audio_ids
                collect_audio_ids(resolved,audio_ids)
            return warnings

    def open(self,payload,bridge):
        with self.lock:
            catalog,rows=self.context(); key,draft=self.validate_clip(payload,catalog['items'],rows,allow_unknown=True); row=rows[key]
            if not row['modelAssetId'].isdigit() or not row['animationAssetId'].isdigit(): raise ValueError('Publish model and animation first')
            definitions=[]
            owner = row.get('owner',row['subjectId'])
            for i, cue in enumerate(draft['markers'],1):
                definitions.append(dict(name=cue['id'],label=f"{i:02d} · {cue['event']} · {(cue['group'].split(':')[1] or cue['group'].split(':')[0])}",
                    variants=self.variants(cue,owner,catalog['items'])))
            session=self.timelines.begin_sound_session(row,draft,definitions)
        # Do not keep a catalog lock while the Studio bridge calls back into host.
        studio=bridge(session,definitions)
        duration=float(studio.get('duration') or 0)
        if duration>0: self.timelines.update_editor_state(dict(sessionId=session['sessionId'],action='ready',duration=duration))
        return dict(session=self.timelines.editor_state(session['sessionId']),studio=studio)
