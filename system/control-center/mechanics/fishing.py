"""Canonical fishing prototype settings and deterministic Luau projection."""
import json, math
from pathlib import Path
from threading import RLock
from .settings import _atomic
ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/fishing.json'
OUTPUT = 'src/shared/fishing/FishingProfile.luau'
LIMITS = {'MaxDistanceStuds':(1,50),'CastDistanceStuds':(1,80),'TugCountMin':(1,20),'TugCountMax':(1,20),'TugIntervalMs':(0,30000),
          'CatchChancePercent':(0,100),'FirstBiteDelayMinMs':(0,30000),'FirstBiteDelayMaxMs':(0,30000),'NextCastDelayMs':(0,10000),'DisplaySeconds':(1,60),
          **{tier+'Weight':(0,1000) for tier in ('Common','Uncommon','Rare','Mystic','Immortal','Hero')},
          **{'Quality'+str(i)+'Weight':(0,1000) for i in range(1,6)}}
DECIMAL = {'CatchChancePercent',*(k for k in LIMITS if k.endswith('Weight'))}
LOCK = RLock()
def validate(values):
    if not isinstance(values,dict) or set(values)!=set(LIMITS): raise ValueError('Complete fishing settings required')
    for key,(low,high) in LIMITS.items():
        value=values[key]
        if type(value) not in (int,float) or not math.isfinite(value) or not low<=value<=high or (key not in DECIMAL and int(value)!=value):
            raise ValueError(f'{key}: expected {low}..{high}')
    if values['TugCountMin']>values['TugCountMax']: raise ValueError('TugCountMin must not exceed TugCountMax')
    if values['FirstBiteDelayMinMs']>values['FirstBiteDelayMaxMs']: raise ValueError('FirstBiteDelayMinMs must not exceed FirstBiteDelayMaxMs')
    if values['CommonWeight']<=0: raise ValueError('CommonWeight must be positive')
    if sum(values['Quality'+str(i)+'Weight'] for i in range(1,6))<=0: raise ValueError('At least one quality weight must be positive')
    return {k:values[k] if k in DECIMAL else int(values[k]) for k in LIMITS}
def load(root=ROOT):
    return validate(json.loads((root/SOURCE).read_text(encoding='utf-8')))

def animation_timing(root=ROOT):
    """Read exact published lengths for UI, without downloading or parsing during requests."""
    doc = json.loads((root/'assets/manifests/character-animations.json').read_text(encoding='utf-8'))
    clips = {c['id']:c for c in doc['clips']}
    stages = {name:[] for name in ('fly','wait','control','pull','end')}
    for b in doc['bindings']:
        if b['scope']!='fishing' or b['slot'] not in stages: continue
        c=clips.get(b['clipId'],{})
        duration=c.get('durationMs')
        if isinstance(duration,int) and duration>0 and c.get('assetId'):
            stages[b['slot']].append({'owner':b['characterId'],'variant':b['variant'],'durationMs':duration})
    return {name:{'minMs':min((r['durationMs'] for r in rows),default=None),
                  'maxMs':max((r['durationMs'] for r in rows),default=None),'clips':rows} for name,rows in stages.items()}

def compiled(values):
    return '-- Generated from config/mechanics/fishing.json. Edit Mechanics / Fishing.\nreturn table.freeze({\n'+''.join(f'    {k} = {v},\n' for k,v in validate(values).items())+'})\n'
def verify(root=ROOT):
    if (root/OUTPUT).read_text(encoding='utf-8')!=compiled(load(root)):raise ValueError('Fishing projection stale')
def save(values,expected,root=ROOT):
    with LOCK:
        previous=load(root)
        if previous!=validate(expected):raise ValueError('Fishing settings changed elsewhere; refresh before saving')
        values=validate(values)
        old=(root/OUTPUT).read_text(encoding='utf-8')
        try:
            _atomic(root/SOURCE,json.dumps(values,indent=2)+'\n')
            _atomic(root/OUTPUT,compiled(values))
        except BaseException:
            _atomic(root/SOURCE,json.dumps(previous,indent=2)+'\n')
            _atomic(root/OUTPUT,old)
            raise
        return values
ITEMS=[{'id':'fishing','title':'Fishing','kind':'Fishing','group':'Fishing','scope':'shared',
        'summary':'Face authored water, E to fish, F to stop. Server-owned catch, repeated automatically.',
        'sockets':[],'sections':[{'title':'Contract','lines':['Uses the existing indexed water surfaces and registered fishing rods.',
        'Each cycle counts automatic tugs and rolls catch probability. Rarity is restricted by rod grade.',
        'The committed item grant uses ordinary inventory receipts. Ground fish is presentation only.']}],
        'sources':['fishing-profile','fishing-service','fishing-water','fishing-catch','fishing-models']}]
