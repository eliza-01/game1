"""Typed cast presentation references into existing published game catalogs."""
import json
import re
from pathlib import Path

from animation_core.common import skill_animation_asset_published, skill_cast_id

VFX = {'cast-aura': 'Cast aura (existing preset)'}
SOUND_EVENTS = {'cast', 'release', 'equip', 'unequip', 'hit', 'step', 'waterenter', 'waterexit'}
SLOT = re.compile(r'[a-z][a-z0-9_]{0,47}')
SOUND_KEY = re.compile(r'[a-z][a-z0-9_]{0,31}\|[a-z0-9_:.-]{1,120}')


def animation_key(value):
    if (not isinstance(value, dict) or set(value) != {'scope', 'slot', 'variant'}
            or value['scope'] not in ('base', 'social', 'emotions', 'skill')
            or not isinstance(value['slot'], str)
            or not (skill_cast_id(value['slot']) if value['scope'] == 'skill' else SLOT.fullmatch(value['slot']))
            or (value['scope'] == 'base' and value['slot'] != 'cast')
            or value['slot'] in {'atk', 'attack', 'death', 'damage', 'hit'}
            or type(value['variant']) is not int or not 1 <= value['variant'] <= 999):
        raise ValueError('Invalid cast animation reference')
    return value['scope'], value['slot'], value['variant']


def validate_shape(presentation):
    if not isinstance(presentation, dict) or set(presentation) - {'vfx', 'animation', 'sound'}:
        raise ValueError('Invalid cast presentation')
    if 'vfx' in presentation and (not isinstance(presentation['vfx'], str) or presentation['vfx'] not in VFX):
        raise ValueError('Unknown cast VFX preset')
    if 'animation' in presentation:
        animation_key(presentation['animation'])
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
            allowed.append(dict(scope=scope,slot=slot,variant=variant,label=f'{slot.replace("_"," ").title()} · {scope} · {variant:02d}'))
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


def options(root):
    root = Path(root)
    return {
        'vfx': [{'id': key,'label': label} for key,label in VFX.items()],
        'animation': animation_options(root),
        'sound': sound_options(root),
    }


def validate_references(presentation, choices):
    if 'animation' in presentation and not any(
        animation_key(presentation['animation']) == tuple(row[k] for k in ('scope','slot','variant'))
        for row in choices['animation']
    ):
        raise ValueError('Cast animation is no longer available for all playable rigs; choose another or None')
    if 'sound' in presentation and not any(row['id'] == presentation['sound'] for row in choices['sound']):
        raise ValueError('Cast sound cue is no longer available; choose another or None')
