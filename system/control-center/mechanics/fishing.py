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

def catch_table(root=ROOT):
    """Read-only projection of registered rods and the exact runtime species pools.

    The level band matches FishingCatchPolicy.MaxTier (tested for every rod).
    Weight previews are computed from the editable settings on the client.
    """
    from services import fish_species, tool_profiles, rarity_contract, equipment_grade_policy
    from services.item_catalog import ItemCatalog
    root = Path(root)
    profiles = tool_profiles.load(root)
    items = ItemCatalog(root).load(registered=True)['items']
    by_slug = {item['slug']: item for item in items if not item.get('retired')}
    rarity = rarity_contract.WEAPON_RARITIES
    groups = {tier: [] for tier in rarity}
    for species in fish_species.load(root)['species']:
        item = by_slug.get(species['id'])
        if item and item['kind'] == 'material' and item['subtype'] == 'raw':
            groups[species['rarity']].append({'id': species['id'], 'itemId': item['id'], 'name': species['name']})
    rows = []
    for item in items:
        profile = profiles.get(item.get('balanceId'))
        if item.get('retired') or item['kind'] != 'tool' or not profile or profile['type'] != 'fishing_rod':
            continue
        level = profile['level']
        grade, required = tool_profiles.equipment_grade(level)
        rows.append({'itemId':item['id'],'profileId':profile['id'],'name':item['name'],'grade':grade,
                     'level':level,'requiredLevel':required,'maxTier':min(len(rarity),level//10+1)})
    rows.sort(key=lambda row:(row['level'],row['itemId']))
    return {'tiers':[{'id':tier,'species':groups[tier]} for tier in rarity], 'rods':rows}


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
        'Each cycle counts automatic tugs and rolls catch probability. Rarity is restricted by rod level band; the two D rods retain different progression caps.',
        'The committed item grant uses ordinary inventory receipts. Ground fish is presentation only.']}],
        'sources':['fishing-profile','fishing-service','fishing-water','fishing-catch','fishing-models']}]
