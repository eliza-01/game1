"""Authoring-only gameplay atlas library and explicit semantic icon assignments."""
import base64
import hashlib
import io
import json
import os
import re
import tempfile
from threading import RLock

from PIL import Image

from services.interface_icon_catalog import GAMEPLAY_ATLAS
from services.item_catalog import ICON_GROUPS, ICON_KEYS
from services.texture_atlas_registry import parse_filename

# Stable consumer identities, not localized labels or GUI instance names.
DEFAULTS = {
    **dict.fromkeys(key for key in ICON_KEYS if key),
    'Attack': 'badge.sword', 'Jump': 'badge.run', 'Coins': 'badge.coins',
    'dagger': 'badge.dagger', 'sword': 'badge.sword', 'bigsword': 'badge.bigsword', 'bow': 'badge.bow',
    'DoorClosed': 'badge.door_closed', 'DoorOpen': 'badge.door_open',
    'LockClosed': 'badge.lock_closed', 'LockOpen': 'badge.lock_open',
    'WeaponMenu': 'badge.sword', 'AppearanceLockClosed': 'badge.lock_closed', 'AppearanceLockOpen': 'badge.lock_open',
    'Fire': None, 'ShutterOpen': None, 'ChestOpen': None, 'Cooking': None,
    'Dialogue': None, 'WaterBucket': None, 'Pickup': None, 'WateringCan': None,
    **dict.fromkeys(('SkillsToggle','GearLeftHand','GearRightHand','WeaponShop','Forge',
                     'SickleAndHammer','Woodworking','skill.house_teleport','skill.town_teleport')),
    'InventoryToggle': 'button.inventory', 'QuestToggle': 'button.quests',
    'GearHead': 'slot.hair_accessory', 'GearShoulders': 'slot.shoulders',
    'GearUpper': 'slot.torso', 'GearGloves': 'slot.gloves',
    'GearAmulet': None, 'GearRing': None,
    'GearLower': 'slot.pants', 'GearBoots': 'slot.boots',
    'EmotesToggle': 'button.emotes', 'FrameBadge': 'frame.badge',
    **dict.fromkeys(('HouseKey', 'ChestKey', 'Aim', 'Settings', 'Save', 'Skill1', 'Skill2', 'Skill3', 'Skill4',
                     'HotbarPage', 'emote.bow', 'emote.clap', 'emote.confused', 'emote.dance', 'emote.laugh',
                     'emote.nod_yes', 'emote.shake_no', 'emote.victory', 'emote.wave')),
}

CONTROL_GROUPS = (
    ('controls', 'HUD controls', ('Attack', 'Jump', 'Aim', 'Settings', 'InventoryToggle', 'QuestToggle',
        'SkillsToggle', 'EmotesToggle', 'HotbarPage', 'WeaponMenu', 'Save', 'AppearanceLockClosed', 'AppearanceLockOpen')),
    ('world_interactions', 'World interactions', ('DoorClosed', 'DoorOpen', 'LockClosed', 'LockOpen',
        'Fire', 'ShutterOpen', 'ChestOpen', 'Cooking', 'Dialogue', 'WaterBucket', 'Pickup', 'WateringCan')),
    ('shops', 'NPC shops', ('WeaponShop', 'Forge', 'SickleAndHammer', 'Woodworking')),
    ('equipment', 'Equipment slots', ('GearHead', 'GearShoulders', 'GearUpper', 'GearGloves', 'GearLower',
        'GearBoots', 'GearAmulet', 'GearRing', 'GearLeftHand', 'GearRightHand', 'dagger', 'sword', 'bigsword', 'bow')),
    ('frames', 'Frames', ('FrameBadge',)),
    ('keys', 'Keys', ('HouseKey', 'ChestKey', *ICON_GROUPS['Keys'])),
    ('skills', 'Skills and travel', ('skill.house_teleport', 'skill.town_teleport', 'Skill1', 'Skill2', 'Skill3', 'Skill4')),
    ('emotes', 'Emotes', tuple(key for key in DEFAULTS if key.startswith('emote.'))),
    *((name.casefold(), name, keys) for name, keys in ICON_GROUPS.items() if name != 'Keys'),
)
ATLAS_CATEGORIES = {'hud', 'inventory', 'abilities'}
SPRITE_GROUPS = {'controls', 'world_interactions', 'shops', 'frames', 'currency', 'equipment', 'weapons',
                 'tools', 'consumables', 'resources', 'keys', 'skills', 'emotes'}
LOCK = RLock()
NAME = re.compile(r'interface_[a-z][a-z0-9_]*_[0-9]{2,}_\d+x\d+_atlas')
CONFIG = 'gameplay_icon_assignments.json'


def folder(root):
    return root / 'assets/authoring/ui'


def atomic(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        tmp = stream.name
        stream.write(content)
    try:
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)


def encoded(data):
    return (json.dumps(data, indent=2, sort_keys=True) + '\n').encode('utf-8')


def names(root):
    return [GAMEPLAY_ATLAS] + sorted(p.stem for p in folder(root).glob('interface_*_atlas.json')
                                     if p.stem != GAMEPLAY_ATLAS and NAME.fullmatch(p.stem))


def read_map(root, name, *, presentation=False):
    """Validate packed cells and optional cell-relative square display crops.

    Review and publication still use the original entire PNG. Both client
    exports and UI previews use the same validated display rectangles.
    """
    if name not in names(root):
        raise ValueError('Unknown gameplay atlas')
    data = json.loads((folder(root) / (name + '.json')).read_text(encoding='utf-8'))
    parsed = parse_filename(name + '.png')
    if data['image'] != name + '.png' or (data['width'],data['height']) != (parsed['width'],parsed['height']):
        raise ValueError('Atlas filename/dimensions mismatch')
    _validate_map_metadata(data)
    for key, rect in data['sprites'].items():
        x,y = rect['offset']; w,h = rect['size']
        if not re.fullmatch(r'[a-zA-Z0-9_.-]+',key) or any(type(v) is not int for v in (x,y,w,h)) or min(x,y)<0 or min(w,h)<=0 or x+w>data['width'] or y+h>data['height']:
            raise ValueError(f'Invalid icon rectangle: {key}')
    crops = data.get('presentationCrops', {})
    if not isinstance(crops, dict) or set(crops) - data['sprites'].keys():
        raise ValueError('Presentation crops must reference existing atlas sprites')
    projected = dict(data['sprites']) if presentation and crops else None
    for key, crop in crops.items():
        cell = data['sprites'][key]
        if (not isinstance(crop, dict) or set(crop) != {'offset', 'size'}
                or not isinstance(crop['offset'], list) or len(crop['offset']) != 2
                or not isinstance(crop['size'], list) or len(crop['size']) != 2):
            raise ValueError(f'Invalid presentation crop: {key}')
        x,y = crop['offset']; w,h = crop['size']
        if (any(type(v) is not int for v in (x,y,w,h)) or min(x,y)<0 or w<=0 or h!=w
                or x+w>cell['size'][0] or y+h>cell['size'][1]):
            raise ValueError(f'Presentation crop must be square and inside its atlas cell: {key}')
        if projected is not None:
            ox,oy = cell['offset']
            projected[key] = {'offset':[ox+x,oy+y], 'size':[w,h]}
    if presentation:
        data.pop('presentationCrops', None)
        if projected is not None:
            data['sprites'] = projected
    return data


def _validate_map_metadata(data):
    sprites = data.get('sprites')
    if not isinstance(sprites, dict):
        raise ValueError('Atlas sprites must be an object')
    category = data.get('category')
    if 'category' in data and (not isinstance(category, str) or category not in ATLAS_CATEGORIES):
        raise ValueError('Unknown gameplay atlas category')
    groups = data.get('spriteGroups')
    if 'spriteGroups' in data and (not isinstance(groups, dict) or groups.keys() != sprites.keys()
            or any(not isinstance(value, str) or value not in SPRITE_GROUPS for value in groups.values())):
        raise ValueError('Every categorized atlas sprite needs a known group')
    standalone = data.get('standaloneSprites')
    if 'standaloneSprites' in data and (not isinstance(standalone, list)
            or any(not isinstance(key, str) or key not in sprites for key in standalone)
            or len(set(standalone)) != len(standalone)):
        raise ValueError('Standalone sprites must be unique known atlas sprites')
    suggested = data.get('recommendedBindings')
    if 'recommendedBindings' in data and (not isinstance(suggested, dict) or suggested.keys() - DEFAULTS.keys()
            or any(not isinstance(value, str) or value not in sprites for value in suggested.values())):
        raise ValueError('Recommended assignments must reference existing control and sprite IDs')


def approved(variant):
    return bool(variant and str(variant.get('moderation_state', '')).casefold() in
                {'approved', 'moderationstateapproved', 'moderation_state_approved'})


def effective(values):
    return {**{state: values.get(state, {'atlas': GAMEPLAY_ATLAS, 'sprite': sprite} if sprite else None)
            for state, sprite in DEFAULTS.items()}, **{state: ref for state, ref in values.items() if state not in DEFAULTS}}


def status_keys(root):
    """Stable IDs from the existing balance owner; no copied skill catalogue."""
    path = root / 'config/balance/gameplay.json'
    if not path.exists():
        return set()
    data = json.loads(path.read_text(encoding='utf-8'))
    return {'status.' + row['id'] for row in data.get('skills', [])
            if isinstance(row, dict) and isinstance(row.get('id'), str)
            and re.fullmatch(r'skill_[a-z0-9_]{1,40}', row['id'])}


def assignments(root):
    path = folder(root) / CONFIG
    return validate(root, json.loads(path.read_text(encoding='utf-8')) if path.exists() else {})


def validate(root, values):
    if not isinstance(values, dict):
        raise ValueError('Unknown gameplay icon consumer')
    # Preserve already-saved references if their authoring row is removed.
    path = folder(root) / CONFIG
    existing = json.loads(path.read_text(encoding='utf-8')) if path.exists() else {}
    allowed = DEFAULTS.keys() | status_keys(root) | {
        key for key in existing if isinstance(key, str)
        and re.fullmatch(r'status\.skill_[a-z0-9_]{1,40}', key)}
    if set(values) - allowed:
        raise ValueError('Unknown gameplay icon consumer')
    result = {}
    maps = {}
    for state, ref in values.items():
        if not isinstance(ref, dict) or set(ref) != {'atlas','sprite'} or not all(isinstance(v,str) for v in ref.values()):
            raise ValueError('Expected atlas and sprite for ' + state)
        name = ref['atlas']
        if name not in maps: maps[name] = read_map(root,name)
        if ref['sprite'] not in maps[name]['sprites']:
            raise ValueError('Unknown sprite for ' + state)
        if ref != {'atlas': GAMEPLAY_ATLAS, 'sprite': DEFAULTS.get(state)}:
            result[state] = ref
    return result


def published(registry, name):
    data = read_map(registry.root, name)
    png = folder(registry.root) / data['image']
    sha = hashlib.sha256(png.read_bytes()).hexdigest()
    with Image.open(png) as image:
        if image.format != 'PNG' or image.size != (data['width'],data['height']):
            raise ValueError('Atlas image dimensions mismatch: ' + name)
    variants = [v for family in registry.catalog(parse_filename(png.name)['atlasKey'])
                for v in family['variants'] if v['filename'] == png.name]
    if len(variants) > 1: raise ValueError('Ambiguous atlas ' + name)
    if variants and variants[0]['current'] and variants[0]['source_sha256'] == sha:
        variant = variants[0]
        if not re.fullmatch(r'[1-9][0-9]*',str(variant['published_id'])):
            raise ValueError('Invalid Image ID for ' + name)
        return variant
    return None


def resolved(registry, values):
    result = {}
    for name in sorted({v['atlas'] for v in values.values()}):
        variant = published(registry,name)
        if not variant: raise ValueError('Publish current atlas before assigning: ' + name)
        if variant.get('moderation_state') in ('Rejected','Blocked'):
            raise ValueError('Atlas moderation rejected: ' + name)
        result[name] = variant
    return result


def overview(registry):
    with LOCK:
        current = assignments(registry.root)
        rows = []
        for name in names(registry.root):
            data = read_map(registry.root,name,presentation=True)
            row = {'name':name,'atlas':data}
            try:
                variant = published(registry,name)
                row['publication'] = {'assetId':str(variant['published_id']), 'moderationState':variant['moderation_state'], 'current':True} if variant else None
                png = (folder(registry.root) / data['image']).read_bytes()
                row['preview'] = 'data:image/png;base64,' + base64.b64encode(png).decode('ascii')
            except (OSError,ValueError) as error:
                row['error'] = str(error)
            rows.append(row)
        from services.gameplay_icon_repack import overview as repack_overview
        return {'atlases':rows, 'defaults':{**DEFAULTS, **dict.fromkeys(status_keys(registry.root) | {k for k in current if k.startswith('status.')})}, 'assignments':current,
                'controlGroups': [{'id': ident, 'label': label, 'keys': keys} for ident,label,keys in CONTROL_GROUPS],
                'repack': repack_overview(registry, current),
                'revision':hashlib.sha256(encoded(current)).hexdigest()}


def import_atlas(registry, payload):
    if not isinstance(payload,dict): raise ValueError('Atlas import object required')
    name = payload.get('filename','')
    if not isinstance(name,str) or not name.endswith('.png') or not NAME.fullmatch(name[:-4]):
        raise ValueError('Use interface_<name>_<version>_<width>x<height>_atlas.png')
    cell = payload.get('cell')
    if type(cell) is not int or cell not in (32,64,128,256):
        raise ValueError('Cell size must be 32, 64, 128 or 256 px')
    raw = payload.get('png','')
    if not isinstance(raw,str) or len(raw)>6*1024*1024: raise ValueError('PNG must be at most 4 MB')
    png = base64.b64decode(raw,validate=True)
    if len(png)>4*1024*1024: raise ValueError('PNG must be at most 4 MB')
    with Image.open(io.BytesIO(png)) as image:
        w,h = image.size
        parsed = parse_filename(name)
        if image.format != 'PNG' or image.mode != 'RGBA' or (w,h) != (parsed['width'],parsed['height']) or max(w,h)>1024 or w%cell or h%cell:
            raise ValueError('RGBA PNG, max 1024×1024, filename dimensions and full square cells required')
        if w*h//(cell*cell)>256: raise ValueError('Maximum 256 cells per atlas')
        alpha = image.getchannel('A')
        if alpha.getextrema()[0] != 0: raise ValueError('Transparent background required')
        sprites = {}
        for y in range(0,h,cell):
            for x in range(0,w,cell):
                if alpha.crop((x,y,x+cell,y+cell)).getbbox():
                    sprites[f'r{y//cell+1:02d}.c{x//cell+1:02d}'] = {'offset':[x,y],'size':[cell,cell]}
        if not sprites: raise ValueError('Atlas contains no visible icons')
    data = {'image':name,'width':w,'height':h,'cell':cell,'padding':4,'sprites':sprites}
    with LOCK:
        path = folder(registry.root) / name
        map_path = path.with_suffix('.json')
        if path.exists() or map_path.exists():
            if path.exists() and map_path.exists() and path.read_bytes()==png and json.loads(map_path.read_text())==data:
                return overview(registry)
            raise ValueError('Atlas version already exists; use a new version, never overwrite')
        atomic(path,png)
        try: atomic(map_path,encoded(data))
        except Exception:
            path.unlink()
            raise
        return overview(registry)


def save(registry,payload):
    from services.gameplay_icon_runtime import export
    if not isinstance(payload,dict): raise ValueError("Assignment object required")
    with LOCK:
        old = assignments(registry.root)
        if payload.get('revision') != hashlib.sha256(encoded(old)).hexdigest():
            raise ValueError('Assignments changed; reload before saving')
        from services.gameplay_icon_repack import prepare_save
        new = prepare_save(registry, old, payload)
        resolved(registry,new)
        path = folder(registry.root) / CONFIG
        previous = path.read_bytes() if path.exists() else None
        atomic(path,encoded(new))
        try: export(registry)
        except Exception:
            if previous is None: path.unlink(missing_ok=True)
            else: atomic(path,previous)
            raise
        return overview(registry)
