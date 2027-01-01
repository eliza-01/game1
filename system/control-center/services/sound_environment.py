"""M797: environment bindings; zone geometry stays owned by LocationStore."""
import hashlib
import json
import math
from pathlib import Path
from services.sound_timelines import atomic_text, approved, runtime_variants
from services import sound_materials as materials, sound_combat as combat
from services import sound_equipment as equipment, sound_interactions as interactions
from services import sound_event_bindings as bindings, sound_fishing as fishing, sound_asset_loops as asset_loops

MANIFEST = 'assets/manifests/sound-environment.json'
RUNTIME = 'src/shared/audio/SoundEnvironmentData.luau'
SLOTS = {'music':'music', 'day':'ambient', 'night':'ambient', 'random':'ambient'}
EVENTS = ('wind','dawn','nightfall','waterenter','waterexit')
LEVEL_EVENTS = {'level_up': 'Level up'}
UPGRADE_EVENTS = {'upgrade_success': 'Upgrade Success', 'upgrade_fail': 'Upgrade Fail'}
PORTAL_EVENTS = {'portal': 'Portal'}
PROGRESSION_EVENTS = {**LEVEL_EVENTS, **UPGRADE_EVENTS, **PORTAL_EVENTS}
PROGRESSION_SECTIONS = [
    {'id': section, 'label': label, 'actions': [
        {'id': event, 'label': title, 'loop': False} for event, title in events.items()
    ]}
    for section, label, events in (
        ('progression', 'Progression', LEVEL_EVENTS), ('upgrade', 'Upgrade', UPGRADE_EVENTS),
        ('portal', 'Portal', PORTAL_EVENTS)
    )
]
DEFAULT = {'priority':0, 'fade':2, 'volume':1, 'intervalMin':15, 'intervalMax':45, **{k:'' for k in SLOTS}}


def encoded(data):
    return json.dumps(data, sort_keys=True, indent=2, allow_nan=False) + '\n'


def source_digest(data,zones):
    ready=sorted(k for k,r in zones.items() if k in data['zones'] and r.get('parts') and not r.get('needsCapture'))
    return hashlib.sha256(encoded({'profiles':data,'readyZones':ready}).encode()).hexdigest()


def number(value, lo, hi, label):
    if type(value) not in (int,float) or not math.isfinite(value) or not lo <= value <= hi:
        raise ValueError(f'{label}: expected {lo}..{hi}')
    return value


class SoundEnvironment:
    def __init__(self, root, catalog, config):
        self.root, self.catalog, self.config = Path(root), catalog, config
        self.lock = catalog.lock if catalog is not None else None

    def load(self):
        p = self.root / MANIFEST
        data = json.loads(p.read_text(encoding='utf-8')) if p.exists() else {'schemaVersion':2,'zones':{},'events':{}}
        return self.validate_document(data)

    @staticmethod
    def validate_document(data):
        if not isinstance(data,dict) or not {'schemaVersion','zones','events'} <= set(data) or set(data) - {'schemaVersion','zones','events','materials','combat','materialCategories','equipment','interactions','progression','fishing','assetLoops'} or data['schemaVersion'] != 2 or not all(isinstance(data[k],dict) for k in ('zones','events')):
            raise ValueError('Invalid environment sound manifest; run M814 migration if upgrading')
        materials.category_overrides(data.get('materialCategories', {}))
        materials.normalize(data.get('materials', {}))
        combat.normalize(data.get('combat', {}))
        equipment.normalize(data.get('equipment', {}))
        interactions.normalize(data.get('interactions', {}))
        fishing.normalize(data.get('fishing', {}))
        asset_loops.normalize(data.get('assetLoops', {}))
        bindings.normalize(data.get('progression', {}), PROGRESSION_EVENTS)
        return data

    def zones(self):
        path = self.root / 'assets/manifests/locations.json'
        if not path.exists(): return {}
        doc = json.loads(path.read_text(encoding='utf-8'))
        if doc.get('schemaVersion') != 2 or doc.get('project') != 'game1': raise ValueError('Zones require volumetric schema 2')
        return doc['records']

    def groups(self):
        groups = {}
        for row in self.catalog.snapshot(self.config())['items']:
            groups.setdefault(row['group'], []).append(row)
        return groups

    def snapshot(self):
        with self.lock:
            data, zones, groups = self.load(), self.zones(), self.groups()
            _, warnings = self.resolve(data,zones,groups)
            return dict(data, assetLoops=asset_loops.normalize(data.get('assetLoops', {})), assetLoopSections=asset_loops.metadata(), fishing=fishing.normalize(data.get('fishing', {})), fishingSections=fishing.metadata(), interactions=interactions.normalize(data.get('interactions', {})),
                progression=bindings.normalize(data.get('progression', {}), PROGRESSION_EVENTS), progressionSections=PROGRESSION_SECTIONS,
                interactionSections=interactions.metadata(), equipment=equipment.normalize(data.get('equipment',{})), equipmentTypes=list(equipment.TYPES), equipmentEvents=list(equipment.EVENTS), materials=materials.normalize(data.get('materials', {})), materialFamilies=list(materials.FAMILIES), materialCategories=materials.category_snapshot(data.get('materialCategories', {})), materialCategoryDefaults=materials.category_snapshot({}), combat=combat.normalize(data.get('combat', {})), impactProfiles={mode:list(combat.WEAPONS[mode]) for mode in combat.MODES}, impactMigration=combat.is_old(data.get('combat',{})), mergeConflicts={'materials':materials.conflicts(data.get('materials',{})), 'combat':combat.conflicts(data.get('combat',{}))}, revision=hashlib.sha256(encoded(data).encode()).hexdigest(),
                locations=[{'id':k,'name':r['name'],'ready':bool(r.get('parts')) and not r.get('needsCapture')} for k,r in sorted(zones.items())],
                groups=[{'id':k,'label':k.replace(':',' ').strip(), 'events':sorted({e for r in rows for e in r['events']}),
                         'approvedByEvent':{e:sum(approved(r) for r in rows if e in r['events']) for e in sorted({e for r in rows for e in r['events']})}} for k,rows in sorted(groups.items()) if not rows[0]['owner']], warnings=warnings)

    @staticmethod
    def normalize_zone(raw):
        if not isinstance(raw,dict) or set(raw)!=set(DEFAULT): raise ValueError('Invalid zone audio profile')
        p = dict(raw)
        number(p['priority'],-100,100,'Priority')
        if type(p['priority']) is not int: raise ValueError('Priority must be integer')
        number(p['volume'],0,1,'Volume'); number(p['fade'],0,10,'Fade'); number(p['intervalMin'],3,600,'Min interval'); number(p['intervalMax'],p['intervalMin'],600,'Max interval')
        if any(not isinstance(p[slot],str) for slot in SLOTS): raise ValueError('Invalid sound group')
        return p

    @staticmethod
    def rows(group, event, groups):
        if not isinstance(group,str): raise ValueError('Invalid sound group')
        return [r for r in groups.get(group,[]) if not r['owner'] and event in r['events']]

    def save(self,payload):
        with self.lock:
            data=self.load()
            if payload.get('revision') != hashlib.sha256(encoded(data).encode()).hexdigest(): raise ValueError('Environment changed; reload before saving')
            zones,groups=self.zones(),self.groups()
            mode=payload.get('mode'); key=payload.get('id'); raw=payload.get('profile')
            if mode=='zone':
                if not isinstance(key,str) or not key: raise ValueError('Zone ID required')
                if raw is None: data['zones'].pop(key,None)
                else:
                    if key not in zones or not zones[key].get('parts') or zones[key].get('needsCapture'): raise ValueError('Capture and save a volume zone first')
                    p=self.normalize_zone(raw)
                    for slot,event in SLOTS.items():
                        if not isinstance(p[slot],str) or (p[slot] and not self.rows(p[slot],event,groups)): raise ValueError(f'{slot}: choose a compatible Common group')
                    data['zones'][key]=p
            elif mode=='events':
                if not isinstance(raw,dict) or set(raw)!=set(EVENTS): raise ValueError('Save all known events together')
                events={}
                for event,group in raw.items():
                    if not isinstance(group,str) or (group and not self.rows(group,event,groups)): raise ValueError('Choose a compatible Common group for '+event)
                    if group: events[event]=group
                data['events']=events
                if 'weaponSwitch' in payload: raise ValueError('Obsolete equipment API; refresh the Sounds page')
                if 'equipment' in payload:
                    bound=equipment.normalize(payload['equipment'])
                    for event, _, group in equipment.entries(bound):
                        if not self.rows(group,event,groups): raise ValueError('Choose a compatible Common '+event+' group')
                    if bound: data['equipment']=bound
                    else: data.pop('equipment',None)
                if 'progression' in payload:
                    bound=bindings.normalize(payload['progression'], PROGRESSION_EVENTS)
                    bindings.check_choices(bound, data.get('progression', {}), groups)
                    if bound: data['progression']=bound
                    else: data.pop('progression', None)
            elif mode=='asset-loops':
                bound=asset_loops.normalize(raw)
                bindings.check_choices(bound, data.get('assetLoops', {}), groups)
                if bound: data['assetLoops']=bound
                else: data.pop('assetLoops', None)
            elif mode=='fishing':
                bound=fishing.normalize(raw)
                bindings.check_choices(bound, data.get('fishing', {}), groups)
                if bound: data['fishing']=bound
                else: data.pop('fishing', None)
            elif mode=='interactions':
                bound=interactions.normalize(raw)
                bindings.check_choices(bound, data.get('interactions', {}), groups)
                if bound: data['interactions']=bound
                else: data.pop('interactions', None)
            elif mode=='materials':
                if (materials.conflicts(data.get('materials',{})) or materials.conflicts(raw)) and payload.get('confirmMerge') is not True:
                    raise ValueError('Confirm material merge after reviewing different Terrain / Assets groups')
                bound=materials.normalize(raw)
                for rows in bound.values():
                    for group in rows.values():
                        if not self.rows(group,'step',groups): raise ValueError('Choose a compatible Common step group')
                if 'materialCategories' in payload:
                    overrides=materials.category_save(payload['materialCategories'])
                    if overrides: data['materialCategories']=overrides
                    else: data.pop('materialCategories',None)
                if bound: data['materials']=bound
                else: data.pop('materials',None)
            elif mode=='combat':
                if not isinstance(raw,dict) or set(raw)-set(combat.MODES):
                    raise ValueError('Save Slash / Blunt / Pierce profiles; reload the Sounds page')
                if combat.is_old(data.get('combat',{})) and payload.get('confirmImpactMigration') is not True:
                    raise ValueError('Confirm impact profile migration after reviewing the selected groups')
                if (combat.conflicts(data.get('combat',{})) or combat.conflicts(raw)) and payload.get('confirmMerge') is not True:
                    raise ValueError('Confirm combat material merge after reviewing different Terrain / Assets groups')
                bound=combat.normalize(raw)
                for _,_,_,group in combat.entries(bound):
                    if not self.rows(group,'hit',groups): raise ValueError('Choose a compatible Common hit group')
                if bound: data['combat']=bound
                else: data.pop('combat',None)
            else: raise ValueError('Unknown environment target')
            resolved,_=self.resolve(data,zones,groups)
            atomic_text(self.root/MANIFEST,encoded(data)); self.write_runtime(resolved)
            return self.snapshot()

    def resolve(self,data,zones,groups):
        result={'zones':{},'events':{},'cues':{},'sourceDigest':source_digest(data,zones)}; warnings=[]
        conflicts=[('Run', materials.conflicts(data.get('materials',{}))), *combat.conflicts(data.get('combat',{})).items()]
        if combat.is_old(data.get('combat',{})):
            warnings.append('Impact profile migration: Melee → Slash / Blunt; Pierce uses Bow bindings where present, Melee otherwise. Review and Save to confirm.')
        for label, rows in conflicts:
            for family, pair in rows.items():
                warnings.append(f'{label} {family}: merge review required; provisional Terrain {pair["terrain"]}, Assets {pair["assets"]}. Both saved until confirmed.')
        def cue(group,event,label):
            if not isinstance(group,str): raise ValueError('Invalid sound group')
            if not group: return None
            cue_id=event+'|'+group
            if cue_id in result['cues']: return cue_id
            variants=runtime_variants(self.rows(group,event,groups),fixed_pitch=event in ('music','ambient'))
            if not variants: warnings.append(label+': no approved compatible sound'); return None
            result['cues'][cue_id]={'group':group,'variants':variants}
            if event in ('step','hit','waterenter','waterexit','equip','unequip'): result['cues'][cue_id]['event']=event
            return cue_id
        for key,raw in data['zones'].items():
            p=self.normalize_zone(raw)
            if key not in zones or not zones[key].get('parts') or zones[key].get('needsCapture'):
                warnings.append(key+': zone missing / needs capture'); continue
            out={k:p[k] for k in ('priority','fade','volume','intervalMin','intervalMax')}
            for slot,event in SLOTS.items():
                c=cue(p[slot],event,key+' '+slot)
                if c: out[slot]=c
            # Silent authored profiles intentionally suppress lower-priority zones.
            result['zones'][key]=out
        for key,group in data['events'].items():
            if key not in EVENTS: raise ValueError('Unknown environment event')
            c=cue(group,key,key)
            if c: result['events'][key]=c
        bound=equipment.compile_bindings(data.get('equipment',{}),cue)
        if bound: result['equipment']=bound
        overrides=materials.category_overrides(data.get('materialCategories',{}))
        if overrides: result['materialCategories']=overrides
        bound=materials.compile_bindings(data.get('materials',{}),cue)
        if bound: result['materials']=bound
        contacts=combat.compile_bindings(data.get('combat',{}),cue)
        if contacts: result['combat']=contacts
        world=bindings.compile_cues(data.get('interactions', {}), groups, result['cues'], warnings,
                                    namespace='interaction', loops=interactions.LOOPS)
        if world: result['interactions']=world
        fish=bindings.compile_cues(data.get('fishing', {}), groups, result['cues'], warnings, namespace='fishing')
        if fish: result['fishing']=fish
        ambient=asset_loops.compile_cues(data.get('assetLoops', {}), groups, result['cues'], warnings)
        if ambient: result['assetLoops']=ambient
        progression=bindings.compile_cues(data.get('progression', {}), groups, result['cues'], warnings,
                                          namespace='progression')
        if progression: result['progression']=progression
        return result,warnings

    @staticmethod
    def compiled(data):
        payload=json.dumps(data,sort_keys=True,separators=(',',':'),allow_nan=False)
        eq='='
        while ']'+eq+']' in payload: eq+='='
        return '-- Generated from sound-environment.json and approved Sound Library.\nlocal HttpService = game:GetService("HttpService")\nreturn table.freeze(HttpService:JSONDecode(['+eq+'['+payload+']'+eq+']))\n'

    def write_runtime(self,data):
        atomic_text(self.root/RUNTIME,self.compiled(data))

    def export(self, *, audio_ids=None):
        with self.lock:
            resolved,warnings=self.resolve(self.load(),self.zones(),self.groups()); self.write_runtime(resolved)
            if audio_ids is not None:
                from services.asset_permissions import collect_audio_ids
                collect_audio_ids(resolved,audio_ids)
            return warnings

    def assert_reassign(self,row):
        group=':'.join((row['owner'],row['name'],row['event']))
        data=self.load()
        if any(group==slot['group'] for slot in data.get('progression',{}).values()):
            raise ValueError('Sound group is bound to Progression; remove binding before moving variants')
        if any(group==slot['group'] for slot in data.get('assetLoops',{}).values()):
            raise ValueError('Sound group is bound to Environment Assets; remove binding before moving variants')
        if any(group==slot['group'] for slot in data.get('fishing',{}).values()):
            raise ValueError('Sound group is bound to Fishing; remove binding before moving variants')
        if any(group==slot['group'] for slot in data.get('interactions',{}).values()):
            raise ValueError('Sound group is bound to Interactions; remove binding before moving variants')
        if any(group==p.get(slot) for p in data['zones'].values() for slot in SLOTS) or group in data['events'].values() or any(group==g for _,_,g in equipment.entries(data.get('equipment',{}))) or group in materials.references(data.get('materials',{})) or any(group==g for _,_,_,g in combat.entries(data.get('combat',{}), legacy=True)):
            raise ValueError('Sound group is bound to Environment; remove binding before moving variants')
