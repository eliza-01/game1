"""One-shot offline migration from M813. Keep logical variant IDs, WAV hashes,
publication history and permission receipts. Never call Open Cloud.
Run with Host Agent and Studio Play stopped; restart Host Agent to export.
"""
from pathlib import Path
import json
import re
import sys
import sqlite3
from contextlib import closing
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from sqlite_connection import connect
from services.sound_environment import MANIFEST as ENV, encoded, SoundEnvironment
from services.sound_mixer import MANIFEST as MIX, SoundMixer, manifest, DEFAULTS, BASE, normalize
from services.sound_timelines import atomic_text
from services.sound_equipment import TYPES, normalize as normalize_equipment
from services.sound_catalog import EVENTS as CATALOG_EVENTS
from threading import RLock

DB = '.control-center/game1_sounds.db'
TIMELINES = 'assets/manifests/sound-timelines.json'
OLD = 'weaponswitch'


def mapped(value):
    if isinstance(value, dict): return {k: mapped(v) for k,v in value.items()}
    if isinstance(value, list): return [mapped(v) for v in value]
    if isinstance(value, str):
        if value.endswith(':weaponswitch'): return value.removesuffix(':weaponswitch')+':equip'
        return re.sub(r'_weaponswitch_(\d+\.wav)$',r'_equip_\1',value)
    return value


def migrate(root=ROOT):
    root = Path(root)
    paths = {p: root/p for p in (ENV, MIX, TIMELINES)}
    original = {p:path.read_text(encoding='utf-8') for p,path in paths.items() if path.exists()}
    env = json.loads(original.get(ENV,'{"schemaVersion":1,"zones":{},"events":{}}'))
    timelines = json.loads(original.get(TIMELINES,'{"clips":{},"events":{}}'))
    # No silent deletion of a customer's previously authored animation cue.
    for key, clip in timelines['clips'].items():
        if any(m.get('event') in ('equip','unequip',OLD) for m in clip['markers']):
            raise ValueError(f'{key}: remove equipment animation markers in M813 before migrating; Equipment owns these events')
    for key, events in timelines['events'].items():
        if set(events) & {'equip','unequip',OLD}:
            raise ValueError(f'{key}: unexpected equipment actor events; review before migration')
    if env.get('schemaVersion') not in (1,2): raise ValueError('Unsupported environment schema')
    env['schemaVersion']=2
    old = env.pop('weaponSwitch',None)
    hands = None
    if old is not None:
        if not isinstance(old,dict) or set(old)-({'hands'}|set(TYPES)) or any(not isinstance(v,str) for v in old.values()):
            raise ValueError('Invalid old weaponSwitch bindings')
        if env.get('equipment'): raise ValueError('Both old and new equipment banks exist; review before migration')
        hands = old.get('hands') or None
        bank = {'equip': {k:v for k,v in old.items() if k!='hands' and v}}
        # If a hands cue was authored, preserve it as a shared unequip sound.
        if hands: bank['unequip'] = dict.fromkeys(TYPES,hands)
        env['equipment'] = normalize_equipment(bank)
    env = mapped(env); timelines = mapped(timelines)
    SoundEnvironment.validate_document(env)
    mix = json.loads(original[MIX]) if MIX in original else None
    mix_changed = False
    if mix is not None:
        if set(mix)!={'schemaVersion','gains'} or type(mix['schemaVersion']) is not int or not isinstance(mix['gains'],dict):
            raise ValueError('Invalid sound mixer manifest')
        gains = mix['gains']
        if mix['schemaVersion']==1:
            if set(gains)!=set(BASE): raise ValueError('Invalid legacy mixer channels')
            gains = {**DEFAULTS,**gains};mix_changed=True
        elif mix['schemaVersion']==2:
            if 'Event_weaponswitch' not in gains or 'Event_unequip' in gains:
                raise ValueError('Conflicting mixer migration; review gains')
            gains['Event_equip'] = gains.pop('Event_weaponswitch')
            gains['Event_unequip'] = DEFAULTS['Event_unequip'];mix_changed=True
        elif mix['schemaVersion']!=3: raise ValueError('Unsupported mixer schema')
        mix['gains']=normalize(gains)
    if not (root/DB).is_file(): raise ValueError('Missing sound registry: '+str(root/DB))
    with connect(root/DB) as db:
        rows = [dict(row) for row in db.execute('SELECT * FROM sound_variants')]
        updates=[]; identities=set(); filenames=set(); groups={}
        hands = mapped(hands)
        for row in rows:
            event = 'equip' if row['event']==OLD else row['event']
            filename = mapped(row['filename']) if row['event']==OLD else row['filename']
            if row['event']==OLD and filename==row['filename']: raise ValueError('Noncanonical old sound filename: '+filename)
            tags = set('equip' if x==OLD else x for x in json.loads(row['events']))
            group = ':'.join((row['owner'],row['name'],event))
            if hands==group: tags.add('unequip')
            if event not in CATALOG_EVENTS or tags-set(CATALOG_EVENTS):
                raise ValueError('Unknown sound event in '+filename)
            identity = (row['owner'],row['name'],event,row['variant'])
            if identity in identities or filename in filenames:
                raise ValueError('Equipment migration filename/group collision: '+filename)
            identities.add(identity);filenames.add(filename);groups.setdefault(group,set()).update(tags)
            if event!=row['event'] or filename!=row['filename'] or tags!=set(json.loads(row['events'])):
                updates.append((event,filename,json.dumps(sorted(tags)),row['id']))
        from services.sound_equipment import entries
        for event,kind,group in entries(env.get('equipment',{})):
            if event not in groups.get(group,set()): raise ValueError(f'{event} {kind}: missing compatible group {group}')
        changes={}
        if ENV in original and json.loads(original[ENV])!=env: changes[ENV]=encoded(env)
        if TIMELINES in original and json.loads(original[TIMELINES])!=timelines: changes[TIMELINES]=encoded(timelines)
        if mix_changed: changes[MIX]=manifest(mix['gains'])
        if updates or changes:
            backup=root/'.control-center'/('m814-backup-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
            backup.mkdir(parents=True)
            with closing(sqlite3.connect(backup/'game1_sounds.db')) as copy: db.backup(copy)
            for path,text in original.items(): (backup/Path(path).name).write_text(text,encoding='utf-8')
            print('M814 backup:',backup)
            try:
                db.execute('BEGIN IMMEDIATE')
                db.executemany('UPDATE sound_variants SET event=?,filename=?,events=? WHERE id=?',updates)
                for path,text in changes.items(): atomic_text(paths[path],text)
                db.commit()
            except BaseException:
                db.rollback()
                for path in changes: atomic_text(paths[path],original[path])
                raise
    SoundMixer(root,RLock()).export()
    print(f'M814: {len(updates)} sound variants migrated; {len(changes)} manifests updated. Restart Control Center to export.')
    return len(updates)


if __name__=='__main__': migrate()
