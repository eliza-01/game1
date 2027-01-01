"""Shared buff and debuff catalogue validation."""
import re
from copy import deepcopy
from decimal import Decimal, ROUND_HALF_UP

DEBUFFS = {'poison','bleed','slow','root','stun','silence'}
BUFFS = {'might','haste','earth','life','wind'}
# Zone passives have no cast, grade, cooldown or expiry. They are never sold.
PASSIVE_BUFFS = {'home_run'}
HOME_RUN_ID = 'skill_home_run'
HOME_RUN_DEFAULT = {'id': HOME_RUN_ID, 'name': 'Home Run', 'owner': 'shared',
                    'effect': 'home_run', 'power': 2}
PERIODIC = {'poison','bleed'}
# Buff progression intentionally differs from equipment level bands. One
# canonical skill per effect and grade, with stable D identifiers.
BUFF_EFFECTS = ('might','earth','life','wind','haste')
GRADES = ('D','C','B','A','S','S+','SS','SS+','SSS','SSS+')
GRADE_BOUNDS = {grade: (max(1,i*10), (i+1)*10-1 if i<9 else 100) for i,grade in enumerate(GRADES)}
def buff_id(effect, grade):
    return 'skill_'+effect+'_'+grade.lower().replace('+','plus')
SHOP_BUFFS = {buff_id(e,g): e for e in BUFF_EFFECTS for g in GRADES}

def migrate_graded_buffs(data):
    rows=data['skills']
    existing={row['id']:row for row in rows}
    for effect in BUFF_EFFECTS:
        base_id=buff_id(effect,'D')
        if base_id not in existing:
            if effect!='haste': raise ValueError('Missing required D buff: '+effect)
            base={'id':base_id,'name':'Haste','owner':'shared','effect':'haste','duration':600,'cooldown':601,'power':20}
            rows.append(base);existing[base_id]=base
        base=existing[base_id]
        for i,grade in enumerate(GRADES):
            identity=buff_id(effect,grade)
            if identity not in existing:
                row=deepcopy(base);row['id']=identity
                row.update(grade=grade,minLevel=GRADE_BOUNDS[grade][0],maxLevel=GRADE_BOUNDS[grade][1])
                row['power']=float((Decimal(str(base['power']))*Decimal('1.2')**i).quantize(Decimal('.01'),rounding=ROUND_HALF_UP))
                rows.append(row);existing[identity]=row
            row=existing[identity]
            lo,hi=GRADE_BOUNDS[grade]
            row.setdefault('grade',grade);row.setdefault('minLevel',lo);row.setdefault('maxLevel',hi)
    for row in rows:
        if row['effect'] in BUFFS and 'grade' not in row:
            row.update(grade='D',minLevel=1,maxLevel=9)
    if HOME_RUN_ID not in existing:
        rows.append(deepcopy(HOME_RUN_DEFAULT))
    return data


def validate(data, number):
    skills = data['skills']
    if not isinstance(skills,list) or len(skills)>128: raise ValueError('Invalid skill catalogue')
    ids = {}
    for s in skills:
        if not isinstance(s,dict) or not isinstance(s.get('effect'),str): raise ValueError('Invalid skill row')
        if s['effect'] in PASSIVE_BUFFS or s.get('id') == HOME_RUN_ID:
            if (set(s) != set(HOME_RUN_DEFAULT) or s.get('id') != HOME_RUN_ID
                    or s.get('effect') != 'home_run' or s.get('owner') != 'shared'
                    or HOME_RUN_ID in ids or not isinstance(s.get('name'), str)
                    or not 1 <= len(s['name']) <= 60 or any(ord(c) < 32 for c in s['name'])):
                raise ValueError('Invalid Home Run passive buff')
            number(s['power'], 1, 4, 'Home Run speed multiplier', False)
            ids[HOME_RUN_ID] = s
            continue
        common = {'id','name','owner','effect','duration'}
        if s['effect'] in BUFFS: common.update({'cooldown','grade','minLevel','maxLevel'})
        fields = {'damagePct','ticksPerSecond'} if s['effect'] in PERIODIC else {'power'}
        if set(s) != common | fields: raise ValueError('Invalid skill row')
        if not isinstance(s['id'],str) or not re.fullmatch(r'skill_[a-z0-9_]{1,40}',s['id']) or s['id'] in ids: raise ValueError('Invalid / duplicate skill ID')
        if not isinstance(s['name'],str) or not 1<=len(s['name'])<=60 or any(ord(c)<32 for c in s['name']): raise ValueError('Invalid skill name')
        if s['owner']!='shared' or s['effect'] not in DEBUFFS|BUFFS: raise ValueError('Unsupported shared effect')
        if s['id'] in SHOP_BUFFS and (s['effect'] != SHOP_BUFFS[s['id']] or not isinstance(s.get('grade'),str) or s['id'] != buff_id(s['effect'],s['grade'])): raise ValueError('Shop buff effect and grade are immutable')
        is_buff = s['effect'] in BUFFS
        number(s['duration'], .5, 3600 if is_buff else 20, 'duration', False)
        if is_buff:
            number(s['cooldown'], s['duration']+1, 7200, 'cooldown', False)
            if not isinstance(s['grade'],str) or s['grade'] not in GRADE_BOUNDS or (s['minLevel'],s['maxLevel']) != GRADE_BOUNDS[s['grade']] or type(s['minLevel']) is not int or type(s['maxLevel']) is not int:
                raise ValueError('Invalid buff grade or level range')
        if s['effect'] in PERIODIC:
            number(s['damagePct'], .01, 100, 'Damage per tick (% Max HP)', False)
            rate = number(s['ticksPerSecond'], .05, 10, 'Ticks/sec', False)
            if rate * s['duration'] < 1 - 1e-8:
                raise ValueError('Ticks/sec and duration must allow at least one tick')
        else:
            number(s['power'], .01 if is_buff else 1, 1000 if is_buff else 100, 'power', False)
            if s['effect'] in {'root','stun','silence'} and s['power']!=100: raise ValueError('Binary control power must be 100')
        ids[s['id']]=s
    if not SHOP_BUFFS.keys() <= ids.keys(): raise ValueError('Missing required graded buff')
    if HOME_RUN_ID not in ids: raise ValueError('Missing required Home Run passive buff')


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
