"""Typed cast presentation references into existing published game catalogs."""
import json
import re
from pathlib import Path

from animation_core.common import skill_animation_asset_published, is_skill_cast_slot
from weapon_store import SCHEMA_VERSION as WEAPON_MANIFEST_SCHEMA, SLUG_RE as WEAPON_SLUG

GOLDEN_SIGIL = 'sweet-home-golden-sigil'
MAX_SIGIL_SHIFT = 10
DEFAULT_COLUMN_TRANSPARENCY_PCT = 81
MAX_GRIP_ANGLE = 180
MAX_PROP_LINGER_MS = 5000
PROP_ANGLES = ('rotationXDeg', 'rotationYDeg', 'rotationZDeg')
MODEL_SHA256 = re.compile(r'[0-9a-f]{64}')
GRIP_ANGLE_FIELDS = {'animatedWeaponGripPitchDeg': 'tilt', 'animatedWeaponGripYawDeg': 'turn',
                     'animatedWeaponGripRollDeg': 'twist'}
GLOW_COLOR = re.compile(r'#[0-9A-Fa-f]{6}')
VFX_TUNING_FIELDS = {'forwardStuds', 'rightStuds', 'glowColor', 'columnTransparencyPct'}
VFX = {
    'cast-aura': 'Cast aura (existing preset)',
    GOLDEN_SIGIL: 'Sweet Home - Golden sigil',
}
SOUND_EVENTS = {'cast', 'release', 'equip', 'unequip', 'hit', 'step', 'waterenter', 'waterexit'}
SLOT = re.compile(r'[a-z][a-z0-9_]{0,47}')
SOUND_KEY = re.compile(r'[a-z][a-z0-9_]{0,31}\|[a-z0-9_:.-]{1,120}')


def animation_key(value):
    if (not isinstance(value, dict) or set(value) != {'scope', 'slot', 'variant'}
            or value['scope'] not in ('base', 'social', 'emotions', 'skill')
            or not isinstance(value['slot'], str)
            or not (is_skill_cast_slot(value['slot']) if value['scope'] == 'skill' else SLOT.fullmatch(value['slot']))
            or (value['scope'] == 'base' and value['slot'] != 'cast')
            or value['slot'] in {'atk', 'attack', 'death', 'damage', 'hit'}
            or type(value['variant']) is not int or not 1 <= value['variant'] <= 999):
        raise ValueError('Invalid cast animation reference')
    return value['scope'], value['slot'], value['variant']


def _bounded_number(value, limit, error):
    if type(value) not in (int, float) or not -limit <= value <= limit:
        raise ValueError(error)
    return int(value) if int(value) == value else value


def _sigil_tuning(value):
    if not isinstance(value, dict) or set(value) - VFX_TUNING_FIELDS:
        raise ValueError('Invalid golden sigil settings')
    normalized = {}
    for key in ('forwardStuds', 'rightStuds'):
        if key in value:
            normalized[key] = _bounded_number(value[key], MAX_SIGIL_SHIFT,
                                              f'{key} must be between -{MAX_SIGIL_SHIFT} and {MAX_SIGIL_SHIFT} studs')
    if 'glowColor' in value:
        color = value['glowColor']
        if not isinstance(color, str) or not GLOW_COLOR.fullmatch(color):
            raise ValueError('Glow color must use #RRGGBB')
        normalized['glowColor'] = color.upper()
    if 'columnTransparencyPct' in value:
        percent = value['columnTransparencyPct']
        if type(percent) not in (int, float) or not 0 <= percent <= 100:
            raise ValueError('Column transparency must be between 0 and 100 percent')
        if percent != DEFAULT_COLUMN_TRANSPARENCY_PCT:
            normalized['columnTransparencyPct'] = int(percent) if int(percent) == percent else percent
    return normalized


def _cast_prop(value):
    if (not isinstance(value, dict) or set(value) - {'weaponSlug', *PROP_ANGLES}
            or not isinstance(value.get('weaponSlug'), str) or not WEAPON_SLUG.fullmatch(value['weaponSlug'])):
        raise ValueError('Cast prop must reference a weapon model by slug')
    normalized = {'weaponSlug': value['weaponSlug']}
    for key in PROP_ANGLES:
        if key in value:
            angle = _bounded_number(value[key], MAX_GRIP_ANGLE,
                                    f'{key} must be between -{MAX_GRIP_ANGLE} and {MAX_GRIP_ANGLE} degrees')
            if angle:
                normalized[key] = angle
    return normalized


def _arrival(value, presentation):
    if not isinstance(value, dict) or set(value) - {'reverseAnimation', 'propLingerMs'}:
        raise ValueError('Invalid arrival presentation')
    reverse = value.get('reverseAnimation', False)
    linger = value.get('propLingerMs', 0)
    if type(reverse) is not bool:
        raise ValueError('Reverse arrival animation must be true or false')
    if type(linger) is not int or not 0 <= linger <= MAX_PROP_LINGER_MS:
        raise ValueError(f'Prop linger must be an integer between 0 and {MAX_PROP_LINGER_MS} ms')
    if reverse and 'animation' not in presentation:
        raise ValueError('Reverse arrival animation requires a cast animation')
    if linger and 'castProp' not in presentation:
        raise ValueError('Prop linger requires a cast prop')
    normalized = {}
    if reverse:
        normalized['reverseAnimation'] = True
    if linger:
        normalized['propLingerMs'] = linger
    return normalized


def validate_shape(presentation):
    if not isinstance(presentation, dict) or presentation.keys() - {
        'vfx', 'vfxTuning', 'animation', 'animatedWeaponGrip', 'sound', 'castProp', 'arrival'
    } - GRIP_ANGLE_FIELDS.keys():
        raise ValueError('Invalid cast presentation')
    presentation = dict(presentation)
    if 'vfx' in presentation and (not isinstance(presentation['vfx'], str) or presentation['vfx'] not in VFX):
        raise ValueError('Unknown cast VFX preset')
    if 'vfxTuning' in presentation:
        if presentation.get('vfx') != GOLDEN_SIGIL:
            raise ValueError('VFX tuning requires the golden sigil preset')
        tuning = _sigil_tuning(presentation['vfxTuning'])
        if tuning:
            presentation['vfxTuning'] = tuning
        else:
            del presentation['vfxTuning']
    if 'animation' in presentation:
        animation_key(presentation['animation'])
    if 'animatedWeaponGrip' in presentation:
        enabled = presentation['animatedWeaponGrip']
        if type(enabled) is not bool:
            raise ValueError('Animated weapon grip must be true or false')
        if not enabled:
            del presentation['animatedWeaponGrip']
        elif 'animation' not in presentation:
            raise ValueError('Animated weapon grip requires a cast animation')
    for key, label in GRIP_ANGLE_FIELDS.items():
        if key not in presentation:
            continue
        if not presentation.get('animatedWeaponGrip'):
            raise ValueError(f'Grip {label} requires the animated weapon grip')
        angle = _bounded_number(presentation[key], MAX_GRIP_ANGLE,
                                f'Grip {label} must be between -{MAX_GRIP_ANGLE} and {MAX_GRIP_ANGLE} degrees')
        if angle:
            presentation[key] = angle
        else:
            del presentation[key]
    if 'castProp' in presentation:
        presentation['castProp'] = _cast_prop(presentation['castProp'])
    if 'arrival' in presentation:
        arrival = _arrival(presentation['arrival'], presentation)
        if arrival:
            presentation['arrival'] = arrival
        else:
            del presentation['arrival']
    if 'sound' in presentation and (not isinstance(presentation['sound'], str) or not SOUND_KEY.fullmatch(presentation['sound'])):
        raise ValueError('Invalid cast sound cue reference')
    return presentation


def _asset_id(value):
    return isinstance(value, str) and value.isascii() and value.isdecimal() and len(value) <= 24 and int(value) > 0


def _binding_key(row):
    if row.get('weaponSet'):
        return None
    try:
        return animation_key({k: row.get(k) for k in ('scope', 'slot', 'variant')})
    except ValueError:
        return None


def animation_options(root):
    path = root / 'assets/manifests/character-animations.json'
    if not path.is_file():
        return []
    document = json.loads(path.read_text(encoding='utf-8'))
    if document.get('schemaVersion') != 2 or document.get('project') != 'game1':
        raise ValueError('Unsupported character animation catalog')
    clips = {row['id']: row for row in document['clips']}
    bindings = {row['id']: row for row in document['bindings']}
    # Current playable profiles; _common is a source that is mapped through the published family registry.
    rigs = {row['characterId'] for row in document['profiles'] if not row['characterId'].endswith('_common')}
    if not rigs:
        return []

    def eligible(binding):
        clip = clips.get(binding.get('clipId'), {})
        if binding.get('scope') == 'skill':
            return binding.get('looped') is False and skill_animation_asset_published(
                clip.get('assetId'), False, clip.get('moderationState'), clip.get('status'))
        return (binding.get('looped') is False and clip.get('status') == 'PUBLISHED'
                and str(clip.get('moderationState', '')).lower() in {'approved', 'moderationstateapproved'}
                and _asset_id(clip.get('assetId')))

    own = {}
    for row in bindings.values():
        key = _binding_key(row)
        if key and row.get('characterId') in rigs:
            own.setdefault((row['characterId'], key), []).append(eligible(row))
    shared = {}
    for row in document.get('shared', []):
        key = _binding_key(row)
        source = bindings.get(row.get('sourceBindingId'), {})
        if (key and row.get('status') == 'PUBLISHED' and _asset_id(row.get('assetId'))
                and _binding_key(source) == key and eligible(source)):
            shared[(row.get('family'), key)] = True
    keys = {key for _,key in own} | {key for _,key in shared}
    allowed = []
    for scope,slot,variant in sorted(keys):
        key = scope,slot,variant
        def available(rig):
            common = shared.get((rig.split('_', 1)[0], key), False)
            if scope == 'skill':
                return any(own.get((rig, key), ())) or common
            return all(own[(rig, key)]) if (rig, key) in own else common

        if all(available(rig) for rig in rigs):
            label = 'Shared spell cast' if scope == 'skill' and slot == 'cast' else slot.replace('_', ' ').title()
            allowed.append(dict(scope=scope,slot=slot,variant=variant,label=f'{label} · {scope} · {variant:02d}'))
    return allowed


def sound_options(root):
    # Read the canonical compiled cue map the game actually plays, never the WAV path or raw Roblox ID.
    path = root / 'src/shared/audio/SoundEnvironmentData.luau'
    if not path.is_file():
        return []
    text = path.read_text(encoding='utf-8')
    match = re.search(r'HttpService:JSONDecode\(\[(=*)\[(.*?)\]\1\]\)', text, re.S)
    if not match:
        raise ValueError('Sound Environment projection is invalid')
    data = json.loads(match[2])
    if not isinstance(data.get('cues'), dict):
        raise ValueError('Sound Environment cue map is invalid')
    return [
        {'id': key, 'label': f"{row.get('group') or key} · {row['event']}"}
        for key,row in sorted(data['cues'].items())
        if SOUND_KEY.fullmatch(key) and isinstance(row, dict) and row.get('event') in SOUND_EVENTS
        and key.startswith(row['event'] + '|') and isinstance(row.get('variants'), list)
        and any(isinstance(v, dict) and _asset_id(v.get('assetId')) for v in row['variants'])
    ]


def cast_prop_options(root):
    # This is the same export that generates the WeaponRegistry used by ResolveVisual.
    path = root / 'assets/manifests/weapons.json'
    if not path.is_file():
        return []
    document = json.loads(path.read_text(encoding='utf-8'))
    if (document.get('schemaVersion') != WEAPON_MANIFEST_SCHEMA or document.get('project') != 'game1'
            or not isinstance(document.get('items'), list)):
        raise ValueError('Unsupported weapon model catalog')
    choices = []
    for row in document['items']:
        slug, digest, path = row.get('slug'), row.get('model_sha256'), row.get('server_storage_path')
        if (isinstance(slug, str) and WEAPON_SLUG.fullmatch(slug)
                and row.get('status') == 'PUBLISHED'
                and str(row.get('moderation_state', '')).lower() in {'approved', 'moderationstateapproved'}
                and _asset_id(row.get('model_asset_id'))
                and isinstance(digest, str) and MODEL_SHA256.fullmatch(digest)
                and row.get('model_published_sha256') == digest
                and isinstance(path, str) and path.startswith('ServerStorage.weapons.')
                and path.endswith(f'.{slug}.model.{slug}')):
            choices.append({'id': slug, 'label': str(row.get('name_en') or slug)})
    return sorted(choices, key=lambda row: (row['label'].casefold(), row['id']))


def options(root):
    root = Path(root)
    return {
        'vfx': [{'id': key,'label': label} for key,label in VFX.items()],
        'animation': animation_options(root),
        'sound': sound_options(root),
        'castProp': cast_prop_options(root),
    }


def validate_references(presentation, choices):
    if 'castProp' in presentation and not any(
        row['id'] == presentation['castProp']['weaponSlug'] for row in choices['castProp']
    ):
        raise ValueError('Cast prop model is not approved and published; choose another or None')
    if 'animation' in presentation and not any(
        animation_key(presentation['animation']) == tuple(row[k] for k in ('scope','slot','variant'))
        for row in choices['animation']
    ):
        raise ValueError('Cast animation is no longer available for all playable rigs; choose another or None')
    if 'sound' in presentation and not any(row['id'] == presentation['sound'] for row in choices['sound']):
        raise ValueError('Cast sound cue is no longer available; choose another or None')
