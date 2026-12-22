"""Shared buff and debuff catalogue validation."""
import re

DEBUFFS = {'poison','bleed','slow','root','stun','silence'}
BUFFS = {'might','haste','earth','life','wind'}
PERIODIC = {'poison','bleed'}
# Stable shop references, not actor ownership. Other casters may use them too.
SHOP_BUFFS = {f'skill_{e}_d': e for e in ('might','earth','life','wind')}


def validate(data, number):
    skills = data['skills']
    if not isinstance(skills,list) or len(skills)>64: raise ValueError('Invalid skill catalogue')
    ids = {}
    for s in skills:
        if not isinstance(s,dict) or not isinstance(s.get('effect'),str): raise ValueError('Invalid skill row')
        common = {'id','name','owner','effect','duration'}
        if s['effect'] in BUFFS: common.add('cooldown')
        fields = {'damagePct','ticksPerSecond'} if s['effect'] in PERIODIC else {'power'}
        if set(s) != common | fields: raise ValueError('Invalid skill row')
        if not isinstance(s['id'],str) or not re.fullmatch(r'skill_[a-z0-9_]{1,40}',s['id']) or s['id'] in ids: raise ValueError('Invalid / duplicate skill ID')
        if not isinstance(s['name'],str) or not 1<=len(s['name'])<=60 or any(ord(c)<32 for c in s['name']): raise ValueError('Invalid skill name')
        if s['owner']!='shared' or s['effect'] not in DEBUFFS|BUFFS: raise ValueError('Unsupported shared effect')
        if s['id'] in SHOP_BUFFS and s['effect'] != SHOP_BUFFS[s['id']]: raise ValueError('Shop buff effect is immutable')
        is_buff = s['effect'] in BUFFS
        number(s['duration'], .5, 3600 if is_buff else 20, 'duration', False)
        if is_buff: number(s['cooldown'], s['duration']+1, 7200, 'cooldown', False)
        if s['effect'] in PERIODIC:
            number(s['damagePct'], .01, 100, 'Damage per tick (% Max HP)', False)
            rate = number(s['ticksPerSecond'], .05, 10, 'Ticks/sec', False)
            if rate * s['duration'] < 1 - 1e-8:
                raise ValueError('Ticks/sec and duration must allow at least one tick')
        else:
            number(s['power'], 1, 100, 'power', False)
            if s['effect'] in {'root','stun','silence'} and s['power']!=100: raise ValueError('Binary control power must be 100')
        ids[s['id']]=s
    if not SHOP_BUFFS.keys() <= ids.keys(): raise ValueError('Missing required D buff')


def migrate_periodic_rates(data, number):
    for row in data['skills']:
        if row['effect'] in DEBUFFS: row.pop('cooldown')
        if row['effect'] in PERIODIC:
            interval = number(row.pop('tick'), .5, row['duration'], 'Old tick interval', False)
            row.pop('power')
            row['damagePct'] = 1
            row['ticksPerSecond'] = 1 / interval
        else:
            row.pop('tick')
