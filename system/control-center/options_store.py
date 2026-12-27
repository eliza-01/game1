from __future__ import annotations

from services.projection_io import atomic_text

import json
import re
import time
import threading
from datetime import datetime, timezone
from services.camera_settings import DEFAULT_CAMERA, normalize_camera
from services.flora_effect_settings import DEFAULTS as FLORA_DEFAULTS, normalize_flora, validate_residents
from services.character_creation_settings import DEFAULTS as CREATION_DEFAULTS, normalize_character_creation
from services.start_plot_settings import effective_start_plot, start_plot_choices, update_start_plot
from services import hud_control_settings, starter_items
from copy import deepcopy
from pathlib import Path


# M322: one versioned visual contract, independently authored per input class.
# Numeric limits are validated here before generation for the Roblox runtime.
HEALTH_UI_DEFAULTS = {
    "desktop": {
        "screen": {"enabled": True, "width": 320, "height": 20, "border": 2, "textSize": 15, "top": 22},
        "self": {"enabled": True, "width": 148, "height": 12, "border": 2, "nameSize": 13, "levelSize": 15, "offsetStuds": 1.7},
        "monster": {"enabled": True, "width": 182, "height": 18, "border": 2.5, "nameSize": 20, "offsetStuds": 2.6, "maxDistanceStuds": 100},
        "colors": {"green": "#45DB8B", "yellow": "#FFC64B", "red": "#FF5B5D"},
    },
    "mobile": {
        "screen": {"enabled": True, "width": 214, "height": 17, "border": 2, "textSize": 13, "top": 35},
        "self": {"enabled": True, "width": 126, "height": 11, "border": 1.7, "nameSize": 12, "levelSize": 13, "offsetStuds": 1.8},
        "monster": {"enabled": True, "width": 150, "height": 15, "border": 2, "nameSize": 17, "offsetStuds": 2.8, "maxDistanceStuds": 100},
        "colors": {"green": "#45DB8B", "yellow": "#FFC64B", "red": "#FF5B5D"},
    },
}
HEALTH_BOUNDS = {
    "width": (60, 560), "height": (6, 60), "border": (0, 8),
    "textSize": (8, 36), "nameSize": (8, 40), "levelSize": (8, 40),
    "offsetStuds": (0, 12), "top": (0, 160), "maxDistanceStuds": (20, 800),
}


def normalize_health_profile(profile, base=None):
    """Canonical full profile. Reject unrecognized fields and non-finite numbers."""
    import math
    if not isinstance(profile, dict):
        raise ValueError('health UI profile must be an object')
    defaults = base or HEALTH_UI_DEFAULTS['desktop']
    result = deepcopy(defaults)
    if set(profile) - set(defaults):
        raise ValueError('unknown health UI section')
    for section, fields in profile.items():
        if not isinstance(fields, dict) or set(fields) - set(defaults[section]):
            raise ValueError(f'invalid health UI {section} fields')
        for key, value in fields.items():
            if key == 'enabled':
                if type(value) is not bool:
                    raise ValueError('health UI enabled must be boolean')
            elif section == 'colors':
                if not isinstance(value, str) or not re.fullmatch(r'#[0-9A-Fa-f]{6}', value):
                    raise ValueError(f'{key} must be an RGB hex color')
                value = value.upper()
            else:
                if type(value) not in (int, float) or not math.isfinite(value):
                    raise ValueError(f'{section}.{key} must be a finite number')
                low, high = HEALTH_BOUNDS[key]
                if not low <= value <= high:
                    raise ValueError(f'{section}.{key} must be {low}..{high}')
            result[section][key] = value
    return result


def normalize_health_ui(change, base=None):
    if not isinstance(change, dict) or set(change) - {'desktop', 'mobile'}:
        raise ValueError('healthUi expects desktop/mobile profiles')
    base = base or HEALTH_UI_DEFAULTS
    return {device: normalize_health_profile(change.get(device, {}), base[device])
            for device in ('desktop', 'mobile')}


# M443: one generated visual contract for interactions, status, feedback, and spends.
# Pixel coordinates are device-relative offsets from the authored anchor.
UI_PROFILE_DEFAULTS = {
    "desktop": {
        "interaction": {"offsetXPx": 0, "offsetYPx": 0, "widthPx": 272, "fontPx": 14},
        "status": {"offsetXPx": 0, "offsetYPx": 0, "titleFontPx": 13, "labelFontPx": 12, "timerFontPx": 11},
        "notification": {"offsetXPx": 0, "offsetYPx": 0, "fontPx": 13, "paddingPx": 5, "durationSeconds": 2.7},
        "resource": {"offsetXPx": 0, "offsetYPx": 0, "fontPx": 18, "paddingPx": 5, "risePx": 34, "durationSeconds": 0.9},
    },
    "mobile": {
        "interaction": {"offsetXPx": 0, "offsetYPx": 0, "widthPx": 272, "fontPx": 14},
        "status": {"offsetXPx": 0, "offsetYPx": 0, "titleFontPx": 13, "labelFontPx": 12, "timerFontPx": 11},
        "notification": {"offsetXPx": 0, "offsetYPx": 0, "fontPx": 13, "paddingPx": 5, "durationSeconds": 2.7},
        "resource": {"offsetXPx": 0, "offsetYPx": 0, "fontPx": 18, "paddingPx": 5, "risePx": 34, "durationSeconds": 0.9},
    },
}
UI_FIELD_BOUNDS = {
    'offsetXPx': (-500, 500), 'offsetYPx': (-500, 500),
    'widthPx': (180, 450), 'fontPx': (10, 36),
    'titleFontPx': (10, 36), 'labelFontPx': (10, 36),
    'timerFontPx': (9, 36), 'paddingPx': (0, 24), 'risePx': (0, 200),
    'durationSeconds': (0.2, 15),
}


def normalize_ui_profile(change, base):
    import math
    if not isinstance(change, dict) or set(change) - set(base):
        raise ValueError('ui profile sections invalid')
    result = deepcopy(base)
    for group, fields in change.items():
        if not isinstance(fields, dict) or set(fields) - set(base[group]):
            raise ValueError(f'ui.{group}: unexpected fields')
        for key, value in fields.items():
            if type(value) not in (int, float) or not math.isfinite(value):
                raise ValueError(f'ui.{group}.{key} must be finite')
            low, high = UI_FIELD_BOUNDS[key]
            if value < low or value > high:
                raise ValueError(f'ui.{group}.{key}: expected {low}..{high}')
            result[group][key] = float(value) if key == 'durationSeconds' else int(value) if value == int(value) else (_ for _ in ()).throw(ValueError(f'ui.{group}.{key}: integer px required'))
    return result


def normalize_ui_presentation(change, base=None):
    if not isinstance(change, dict) or set(change) - {'desktop', 'mobile'}:
        raise ValueError('uiPresentation expects desktop/mobile profiles')
    base = base or UI_PROFILE_DEFAULTS
    return {device: normalize_ui_profile(change.get(device, {}), base[device])
            for device in ('desktop', 'mobile')}


# M452: per-asset mechanical rotations. Rendering uses one source of truth
# published into GameOptionsRegistry, not a client-side hard-coded period.
ROTATION_DEFAULTS = {
    'windmill_02': {'enabled': True, 'secondsPerRevolution': 3.0},
}


def normalize_rotations(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - set(ROTATION_DEFAULTS):
        raise ValueError('rotations: unsupported asset')
    result = deepcopy(base or ROTATION_DEFAULTS)
    for slug, row in change.items():
        if not isinstance(row, dict) or set(row) - {'enabled', 'secondsPerRevolution'}:
            raise ValueError(f'rotations.{slug}: unknown field')
        if 'enabled' in row:
            if type(row['enabled']) is not bool:
                raise ValueError(f'rotations.{slug}.enabled must be boolean')
            result[slug]['enabled'] = row['enabled']
        if 'secondsPerRevolution' in row:
            value = row['secondsPerRevolution']
            if type(value) not in (int, float) or not math.isfinite(value) or not 0.25 <= value <= 120:
                raise ValueError(f'rotations.{slug}.secondsPerRevolution must be 0.25..120 seconds')
            result[slug]['secondsPerRevolution'] = float(value)
    return result


# M769: only the gates' new motion settings are added. The existing rotations
# key stays the canonical windmill storage; its editor moves to Mechanics.
# M787: one bounded client-only grass profile. Existing gate settings are untouched.
GRASS_DEFAULTS = {
    'enabled': True, 'windEnabled': True, 'contactEnabled': True, 'leafBurstEnabled': True,
    'windDegrees': 8.0, 'windPeriod': 2.5, 'windDirection': 45.0, 'windWavelength': 18.0,
    'contactRadius': 3.5, 'contactDegrees': 35.0, 'recoverySeconds': 0.45,
    'nearDistance': 35.0, 'farDistance': 80.0, 'maxBones': 288,
}
GRASS_LIMITS = {
    'windDegrees': (0, 30), 'windPeriod': (0.25, 30), 'windDirection': (0, 360),
    'windWavelength': (2, 200), 'contactRadius': (0.5, 12), 'contactDegrees': (0, 65),
    'recoverySeconds': (0.1, 5), 'nearDistance': (5, 100), 'farDistance': (5, 160),
    'maxBones': (12, 600),
}
ASSET_MECHANICS_DEFAULTS = {
    'gates_01': {'openSeconds': 1.0, 'closeSeconds': 1.0, 'reverse': False, 'openDistance': 12.0, 'closeDistance': 16.0},
    'grass_02': GRASS_DEFAULTS,
    'chest_01': {'openDegrees': 55.0, 'openSeconds': 0.4, 'closeSeconds': 0.4, 'reverse': False},
}


def normalize_asset_mechanics(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - set(ASSET_MECHANICS_DEFAULTS):
        raise ValueError('assetMechanics: unsupported asset')
    result = deepcopy(ASSET_MECHANICS_DEFAULTS)
    if base is not None:
        result = normalize_asset_mechanics(base)
    for slug, row in change.items():
        if not isinstance(row, dict) or set(row) - set(result[slug]):
            raise ValueError(f'assetMechanics.{slug}: unknown field')
        for field, value in row.items():
            if slug == 'chest_01':
                if field == 'reverse':
                    if type(value) is not bool:
                        raise ValueError('chest_01.reverse must be boolean')
                else:
                    low, high = (1, 180) if field == 'openDegrees' else (0.1, 10)
                    if type(value) not in (int, float) or not math.isfinite(value) or not low <= value <= high:
                        raise ValueError(f'chest_01.{field} must be {low}..{high}')
                    value = float(value)
                result[slug][field] = value
                continue
            if slug == 'grass_02':
                if field in ('enabled', 'windEnabled', 'contactEnabled', 'leafBurstEnabled'):
                    if type(value) is not bool:
                        raise ValueError(f'grass_02.{field} must be boolean')
                else:
                    low, high = GRASS_LIMITS[field]
                    if (type(value) not in (int, float) or not math.isfinite(value)
                            or not low <= value <= high or (field == 'maxBones' and type(value) is not int)):
                        raise ValueError(f'grass_02.{field} must be {low}..{high}' + (' integer' if field == 'maxBones' else ''))
                result[slug][field] = value
                continue
            if field == 'reverse':
                if type(value) is not bool:
                    raise ValueError('gates_01.reverse must be boolean')
            elif field in ('openDistance', 'closeDistance'):
                if type(value) not in (int, float) or not math.isfinite(value) or not 1 <= value <= 100:
                    raise ValueError(f'gates_01.{field} must be 1..100 studs')
            elif type(value) not in (int, float) or not math.isfinite(value) or not 0.25 <= value <= 10:
                raise ValueError(f'gates_01.{field} must be 0.25..10 seconds')
            result[slug][field] = value if field == 'reverse' else float(value)
    grass = result['grass_02']
    if grass['nearDistance'] > grass['farDistance']:
        raise ValueError('grass_02.nearDistance must not exceed farDistance')
    gate = result['gates_01']
    if gate['closeDistance'] < gate['openDistance'] + 1:
        raise ValueError('gates_01.closeDistance must be at least openDistance + 1 stud')
    return result


# Streaming radii belong to Workspace / the published Place, not to a player.
# The command-bar helper in Asset Manager applies this value in Studio Edit.
def normalize_world_streaming(change, base=None):
    if not isinstance(change, dict) or set(change) - {'targetRadiusStuds'}:
        raise ValueError('worldStreaming accepts targetRadiusStuds only')
    result = deepcopy(base or {'targetRadiusStuds': 150})
    value = change.get('targetRadiusStuds', result['targetRadiusStuds'])
    if type(value) is not int or not (96 <= value <= 4096):
        raise ValueError('worldStreaming.targetRadiusStuds must be an integer 96..4096')
    result['targetRadiusStuds'] = value
    return result


# M660: independent static world observation, not native Workspace streaming.
def normalize_static_world_lod(change, base=None):
    import math
    defaults = {'intervalMs': 500, 'movementStuds': 2.0}
    if not isinstance(change, dict) or set(change) - set(defaults):
        raise ValueError('staticWorldLod accepts intervalMs/movementStuds only')
    result = {**defaults, **(base or {}), **change}
    interval, movement = result['intervalMs'], result['movementStuds']
    if type(interval) is not int or not 50 <= interval <= 5000:
        raise ValueError('staticWorldLod.intervalMs must be an integer 50..5000')
    if type(movement) not in (int, float) or not math.isfinite(movement) or not 0 <= movement <= 100:
        raise ValueError('staticWorldLod.movementStuds must be finite 0..100')
    return {'intervalMs': interval, 'movementStuds': float(movement)}


# Shared server MNPC rig demand, independent of visual LOD and AI cadence.
def normalize_mnpc_demand(change, base=None):
    if not isinstance(change, dict) or set(change) - {'enabled'}:
        raise ValueError('mnpcDemand accepts enabled only')
    value = change.get('enabled', (base or {}).get('enabled', False))
    if type(value) is not bool:
        raise ValueError('mnpcDemand.enabled must be boolean')
    return {'enabled': value}


# Diagnostic master switch for world socket services. Absent on old saves = ON.
def normalize_socket_runtime(change, base=None):
    if not isinstance(change, dict) or set(change) - {'enabled'}:
        raise ValueError('socketRuntime accepts enabled only')
    value = change.get('enabled', (base or {}).get('enabled', True))
    if type(value) is not bool:
        raise ValueError('socketRuntime.enabled must be boolean')
    return {'enabled': value}


# Player movement physics (shared on PC and mobile; does not modify Workspace.Gravity).
def normalize_player_jump(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - {'heightMultiplier', 'descentTimeMultiplier'}:
        raise ValueError('playerJump accepts heightMultiplier/descentTimeMultiplier only')
    result = deepcopy(base or {'heightMultiplier': 2.0, 'descentTimeMultiplier': 2.0})
    for key in ('heightMultiplier', 'descentTimeMultiplier'):
        value = change.get(key, result[key])
        if type(value) not in (int, float) or not math.isfinite(value) or not 0.5 <= value <= 4:
            raise ValueError(f'playerJump.{key} must be finite 0.5..4')
        result[key] = float(value)
    return result


PLAYER_SWIMMING_DEFAULTS = {
    'enabled': True, 'speedMultiplier': 0.6, 'idleImmersionStuds': 2.2,
    'moveImmersionStuds': 2.2, 'jumpHeightMultiplier': 1.0,
    'bobAmplitude': 0.08, 'bobPeriod': 2.0,
}


def normalize_player_swimming(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - (set(PLAYER_SWIMMING_DEFAULTS) | {'immersionStuds'}):
        raise ValueError('playerSwimming: unknown field')
    change = dict(change)
    # M772: migrate authored depth to both slots; explicit split values win.
    if 'immersionStuds' in change:
        old = change.pop('immersionStuds')
        if type(old) not in (int, float) or not math.isfinite(old):
            raise ValueError('playerSwimming.immersionStuds must be finite')
        change.setdefault('idleImmersionStuds', old)
        change.setdefault('moveImmersionStuds', old)
    result = deepcopy(PLAYER_SWIMMING_DEFAULTS)
    if base is not None:
        result.update(normalize_player_swimming(base))
    bounds = {'speedMultiplier': (0.1, 1.0), 'jumpHeightMultiplier': (0.1, 4.0),
              'bobAmplitude': (0.0, 0.2), 'bobPeriod': (1.0, 8.0)}
    for key, value in change.items():
        if key == 'enabled':
            if type(value) is not bool:
                raise ValueError('playerSwimming.enabled must be boolean')
        else:
            if type(value) not in (int, float) or not math.isfinite(value):
                raise ValueError(f'playerSwimming.{key} must be finite')
            if key in bounds:
                low, high = bounds[key]
                if not low <= value <= high:
                    raise ValueError(f'playerSwimming.{key} must be finite {low}..{high}')
            value = float(value)
        result[key] = value
    return result


NPC_OVERHEAD_DEFAULTS = {
    "desktop": {"nameRadiusStuds": 70, "healthRadiusStuds": 70},
    "mobile": {"nameRadiusStuds": 70, "healthRadiusStuds": 70},
}


def normalize_npc_overhead(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - {'desktop', 'mobile'}:
        raise ValueError('npcOverhead requires desktop/mobile profiles')
    result = deepcopy(base or NPC_OVERHEAD_DEFAULTS)
    for device, fields in change.items():
        if not isinstance(fields, dict) or set(fields) - {'nameRadiusStuds', 'healthRadiusStuds'}:
            raise ValueError('invalid NPC overhead fields')
        for key, value in fields.items():
            if type(value) not in (int, float) or not math.isfinite(value) or not 10 <= value <= 800:
                raise ValueError(f'npcOverhead.{device}.{key} must be 10..800')
            result[device][key] = float(value)
    return result


MONSTER_NAV_FIELDS = {
    'sampleSeconds': (1, .5, 3), 'stuckPercent': (50, 10, 90),
    'stuckReturnSeconds': (30, 5, 300),
    'searchDistance': (40, 10, 100),
    'routeConnectionHeight': (2, 0, 100),
    'blockedRetreatBuffer': (2, 0, 20),
    'blockedRetreatSpeedMultiplier': (1, 0.1, 5),
    'blockedReengageSpeedMultiplier': (1.5, 0.1, 5),
    'rescueRouteSpeedMultiplier': (1.5, 0.1, 5),
    'searchWidth': (60, 10, 120), 'recheckSeconds': (1, .5, 3),
}


def normalize_monster_ai(change, base=None):
    import math
    if not isinstance(change, dict) or set(change) - {'noDamageReturnSeconds', 'experimentalNavigation', 'adaptiveLod', 'navigationBudget'}:
        raise ValueError('invalid monsterAi fields')
    result = deepcopy(base or {'noDamageReturnSeconds': 30})
    value = change.get('noDamageReturnSeconds', result['noDamageReturnSeconds'])
    if type(value) not in (int, float) or not math.isfinite(value) or not 1 <= value <= 3600:
        raise ValueError('monster return delay must be 1..3600 seconds')
    result['noDamageReturnSeconds'] = float(value)
    config = result.get('experimentalNavigation', {})
    update = change.get('experimentalNavigation', {})
    # M578: discard the retired lift speed when reading older saved Options.
    if not isinstance(update, dict) or set(update) - (set(MONSTER_NAV_FIELDS) | {'enabled', 'runtimeEnabled', 'climbSpeed'}):
        raise ValueError('invalid experimental navigation fields')
    enabled = update.get('enabled', config.get('enabled', True))
    if type(enabled) is not bool:
        raise ValueError('experimentalNavigation.enabled must be boolean')
    runtime_enabled = update.get('runtimeEnabled', config.get('runtimeEnabled', False))
    if type(runtime_enabled) is not bool:
        raise ValueError('experimentalNavigation.runtimeEnabled must be boolean')
    out = {'enabled': enabled, 'runtimeEnabled': runtime_enabled}
    for name, (default, lo, hi) in MONSTER_NAV_FIELDS.items():
        n = update.get(name, config.get(name, default))
        if type(n) not in (int,float) or not math.isfinite(n) or not lo <= n <= hi:
            raise ValueError(f'{name} must be {lo}..{hi}')
        out[name] = n
    result['experimentalNavigation'] = out
    old_lod = result.get('adaptiveLod', {})
    lod = change.get('adaptiveLod', {})
    if not isinstance(lod, dict) or set(lod) - {'enabled', 'dormantSeconds'}:
        raise ValueError('invalid adaptive AI LOD fields')
    lod_enabled = lod.get('enabled', old_lod.get('enabled', True))
    seconds = lod.get('dormantSeconds', old_lod.get('dormantSeconds', 2))
    if type(lod_enabled) is not bool:
        raise ValueError('adaptiveLod.enabled must be boolean')
    if type(seconds) not in (int, float) or not math.isfinite(seconds) or not 0.3 <= seconds <= 2:
        raise ValueError('adaptiveLod.dormantSeconds must be 0.3..2')
    result['adaptiveLod'] = {'enabled': lod_enabled, 'dormantSeconds': seconds}
    budget = change.get('navigationBudget', {})
    previous = result.get('navigationBudget', {})
    if not isinstance(budget, dict) or set(budget) - {'concurrent', 'startsPerSecond'}:
        raise ValueError('invalid navigation budget fields')
    out_budget = {}
    for key, default, maximum in (('concurrent', 2, 8), ('startsPerSecond', 8, 30)):
        n = budget.get(key, previous.get(key, default))
        if type(n) not in (int, float) or not math.isfinite(n) or not 1 <= n <= maximum or n != int(n):
            raise ValueError(f'navigationBudget.{key} must be an integer 1..{maximum}')
        out_budget[key] = int(n)
    result['navigationBudget'] = out_budget
    return result


def migrate_debug_ui(saved):
    """One-time persisted M595 schema migration; no legacy API writes."""
    if not isinstance(saved, dict):
        raise ValueError('debugUi expects an object')
    result = deepcopy(saved)
    profiles = [result.pop(key, None) for key in ('desktop', 'mobile')]
    result.pop('publishedPlaceId', None)
    if 'showPublishedControls' not in result:
        result['showPublishedControls'] = any(isinstance(profile, dict) and
            profile.get('showPublishedControls') is True for profile in profiles)
    return normalize_debug_ui(result)


def normalize_debug_ui(change, base=None):
    fields = {'showPublishedControls', 'startInHub', 'startedLanguage', 'startLocale'}
    if not isinstance(change, dict) or set(change) - fields:
        raise ValueError('debugUi expects global controls')
    result = deepcopy(DEFAULT_PAYLOAD['debugUi'])
    if base is not None:
        result.update(normalize_debug_ui(base))
    for key, value in change.items():
        if key == 'startLocale':
            if value not in ('auto','ru-ru','en-us','de-de','zh-cn','it-it','es-es','fr-fr','pt-br','ja-jp','ko-kr'):
                raise ValueError('debugUi.startLocale unsupported')
        elif type(value) is not bool:
            raise ValueError(f'debugUi.{key} must be boolean')
        result[key] = value
    return result


def lua_literal(value, indent=1):
    """Only validated options are serialized; never execute user-provided Lua."""
    pad = '\t' * indent
    if isinstance(value, dict):
        return 'table.freeze({\n' + ''.join(
            f'{pad}\t{key} = {lua_literal(item, indent + 1)},\n'
            for key, item in value.items()) + pad + '})'
    if isinstance(value, list):
        return 'table.freeze({' + ', '.join(lua_literal(item, indent + 1) for item in value) + '})'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, (int, float)):
        return f'{value:.12g}'
    return json.dumps(value)


MOBILE_UI_DEFAULTS = {
    "hideMoveStick": False, "showMoveStickOnPress": False,
    "zoomMinStuds": 4.0, "zoomMaxStuds": 18.0, "pinchZoneRightPercent": 83.0,
}

def normalize_mobile_ui(change, base=None):
    import math
    if not isinstance(change, dict) or not change or set(change) - set(MOBILE_UI_DEFAULTS):
        raise ValueError('Mobile UI fields invalid')
    result = {**MOBILE_UI_DEFAULTS, **(base or {}), **change}
    for key in ('hideMoveStick', 'showMoveStickOnPress'):
        if type(result[key]) is not bool:
            raise ValueError(f'mobileUi.{key} must be boolean')
    for key in ('zoomMinStuds', 'zoomMaxStuds'):
        value = result[key]
        if type(value) not in (int, float) or not math.isfinite(value) or not 1 <= value <= 100:
            raise ValueError(f'mobileUi.{key}: expected 1..100 studs')
        result[key] = float(value)
    zone = result['pinchZoneRightPercent']
    if type(zone) not in (int, float) or not math.isfinite(zone) or not 0 <= zone <= 100:
        raise ValueError('mobileUi.pinchZoneRightPercent: expected 0..100 percent')
    result['pinchZoneRightPercent'] = float(zone)
    if result['zoomMinStuds'] > result['zoomMaxStuds']:
        raise ValueError('Minimum zoom distance must not exceed maximum')
    return result


DEFAULT_PAYLOAD = {
    "schemaVersion": 1,
    "project": "game1",
    "combat": {
        "stateDurationSeconds": 6.0,
        "weaponBounceEnabled": False,
    },
    "camera": DEFAULT_CAMERA.copy(),
    "healthUi": deepcopy(HEALTH_UI_DEFAULTS),
    "uiPresentation": deepcopy(UI_PROFILE_DEFAULTS),
    "mobileUi": deepcopy(MOBILE_UI_DEFAULTS),
    "socketRuntime": {"enabled": True},
    "rotations": deepcopy(ROTATION_DEFAULTS),
    "assetMechanics": deepcopy(ASSET_MECHANICS_DEFAULTS),
    "flora": deepcopy(FLORA_DEFAULTS),
    "characterCreation": deepcopy(CREATION_DEFAULTS),
    "npcOverhead": deepcopy(NPC_OVERHEAD_DEFAULTS),
    "monsterAi": normalize_monster_ai({}),
    "mnpcDemand": normalize_mnpc_demand({}),
    "staticWorldLod": normalize_static_world_lod({}),
    "worldStreaming": {"targetRadiusStuds": 150},
    "playerJump": {"heightMultiplier": 2.0, "descentTimeMultiplier": 2.0},
    "playerSwimming": deepcopy(PLAYER_SWIMMING_DEFAULTS),
    "debugUi": {"showPublishedControls": False, "startInHub": False, "startedLanguage": False, "startLocale": "auto"},
    "cameraPresets": [],
    "activeCameraPreset": "",
    "characterAnimations": {
        "deathPlaybackPercent": 100.0,
        "revivePlaybackPercent": 100.0,
    },
}


class OptionsStore:
    def __init__(self, root: Path, *, atlases=None):
        self.root = Path(root)
        self._atlases = atlases
        self.manifest_path = self.root / "assets/manifests/options.json"
        self.registry_path = self.root / "src/shared/GameOptionsRegistry.luau"
        self._debug_lock = threading.Lock()
        self._options_lock = threading.Lock()
        self._camera_draft = None  # transient Studio debug preview; never auto-saved
        self._camera_draft_at = 0
        self._health_draft = None
        self._health_draft_at = 0
        self._ui_draft = None
        self._ui_draft_at = 0
        self._ensure()

    def _read(self) -> dict:
        return json.loads(self.manifest_path.read_text(encoding="utf-8"))

    def _validate(self, payload: dict):
        if int(payload.get("schemaVersion") or 0) != 1:
            raise ValueError("unsupported options schema")
        combat = payload.get("combat") or {}
        duration = float(combat.get("stateDurationSeconds") or 0)
        if not (0 <= duration <= 3600):
            raise ValueError("combat state duration must be 0..3600 seconds")
        if type(combat.get("weaponBounceEnabled", False)) is not bool:
            raise ValueError("combat.weaponBounceEnabled must be boolean")
        normalize_camera(payload.get("camera") or {})
        presets = payload.get("cameraPresets") or []
        if not isinstance(presets, list) or len(presets) > 32:
            raise ValueError('camera presets must be a list of up to 32 presets')
        names = set()
        for row in presets:
            if not isinstance(row, dict) or not re.fullmatch(r'[\w .-]{1,40}', str(row.get('name') or '')):
                raise ValueError('invalid camera preset name')
            if row['name'] in names:
                raise ValueError('duplicate camera preset name')
            names.add(row['name'])
            normalize_camera(row.get('settings') or {})
        normalize_health_ui(payload.get('healthUi', HEALTH_UI_DEFAULTS))
        normalize_ui_presentation(payload.get('uiPresentation', UI_PROFILE_DEFAULTS))
        normalize_mobile_ui(payload.get('mobileUi', MOBILE_UI_DEFAULTS))
        hud_control_settings.normalize_hud_controls(payload.get('hudControls', {}))
        normalize_socket_runtime(payload.get('socketRuntime', DEFAULT_PAYLOAD['socketRuntime']))
        normalize_rotations(payload.get('rotations', ROTATION_DEFAULTS))
        normalize_asset_mechanics(payload.get('assetMechanics', ASSET_MECHANICS_DEFAULTS))
        validate_residents(self.root, normalize_flora(payload.get('flora', FLORA_DEFAULTS)))
        normalize_character_creation(payload.get('characterCreation', CREATION_DEFAULTS))
        if 'startPlot' in payload:
            effective_start_plot(payload)
        starter_items.normalize_starter_items(payload.get('starterItems', []))
        normalize_npc_overhead(payload.get('npcOverhead', NPC_OVERHEAD_DEFAULTS))
        normalize_monster_ai(payload.get('monsterAi', DEFAULT_PAYLOAD['monsterAi']))
        normalize_mnpc_demand(payload.get('mnpcDemand', DEFAULT_PAYLOAD['mnpcDemand']))
        normalize_static_world_lod(payload.get('staticWorldLod', DEFAULT_PAYLOAD['staticWorldLod']))
        normalize_world_streaming(payload.get('worldStreaming', DEFAULT_PAYLOAD['worldStreaming']))
        normalize_player_jump(payload.get('playerJump', DEFAULT_PAYLOAD['playerJump']))
        normalize_player_swimming(payload.get('playerSwimming', PLAYER_SWIMMING_DEFAULTS))
        normalize_debug_ui(payload.get('debugUi', DEFAULT_PAYLOAD['debugUi']))
        animations = payload.get("characterAnimations") or {}
        for key in ("deathPlaybackPercent", "revivePlaybackPercent"):
            percent = float(animations.get(key) or 0)
            if not (1 <= percent <= 400):
                raise ValueError(f"{key} must be 1..400 percent")

    def _write_registry(self, payload: dict):
        combat = payload["combat"]
        animations = payload["characterAnimations"]
        hud_controls = hud_control_settings.normalize_hud_controls(payload.get('hudControls', {}))
        camera = normalize_camera(payload.get("camera") or {})
        plot = effective_start_plot(payload) if 'startPlot' in payload else None
        if plot is not None and 'debugHouseSlug' not in payload['startPlot']:
            # Existing explicit v1 options already have a byte-stable projection.
            # The runtime supplies the same legacy house until the next authored save.
            del plot['debugHouseSlug']
        lines = [
            "-- generated by Asset Manager. do not edit by hand.",
            "return table.freeze({",
            "\tschemaVersion = 1,",
            '\tproject = "game1",',
            "\tcombat = table.freeze({",
            f"\t\tstateDurationSeconds = {float(combat['stateDurationSeconds']):.12g},",
            f"\t\tweaponBounceEnabled = {lua_literal(combat.get('weaponBounceEnabled', False))},",
            "\t}),",
            "\tcamera = table.freeze({",
            *(f"\t\t{key} = {value:.12g}," for key,value in camera.items()),
            "\t}),",
            "\thealthUi = " + lua_literal(normalize_health_ui(payload.get('healthUi', HEALTH_UI_DEFAULTS))) + ",",
            "\tuiPresentation = " + lua_literal(normalize_ui_presentation(payload.get('uiPresentation', UI_PROFILE_DEFAULTS))) + ",",
            *(["\tmobileUi = " + lua_literal(normalize_mobile_ui(payload["mobileUi"])) + ","] if "mobileUi" in payload else []),
            *(["\thudControls = " + lua_literal(hud_controls) + ","] if hud_controls else []),
            "\tsocketRuntime = " + lua_literal(normalize_socket_runtime(payload.get('socketRuntime', DEFAULT_PAYLOAD['socketRuntime']))) + ",",
            "\trotations = " + lua_literal(normalize_rotations(payload.get('rotations', ROTATION_DEFAULTS))) + ",",
            "\tassetMechanics = " + lua_literal(normalize_asset_mechanics(payload.get('assetMechanics', ASSET_MECHANICS_DEFAULTS))) + ",",
            "\tflora = " + lua_literal(normalize_flora(payload.get('flora', FLORA_DEFAULTS))) + ",",
            "\tcharacterCreation = " + lua_literal(normalize_character_creation(payload.get('characterCreation', CREATION_DEFAULTS))) + ",",
            *(["\tstarterItems = " + lua_literal(starter_items.normalize_starter_items(payload['starterItems'])) + ","] if 'starterItems' in payload else []),
            *(["\tstartPlot = " + lua_literal(plot) + ","] if plot is not None else []),
            "\tnpcOverhead = " + lua_literal(normalize_npc_overhead(payload.get('npcOverhead', NPC_OVERHEAD_DEFAULTS))) + ",",
            "\tmonsterAi = " + lua_literal(normalize_monster_ai(payload.get('monsterAi', DEFAULT_PAYLOAD['monsterAi']))) + ",",
            "\tmnpcDemand = " + lua_literal(normalize_mnpc_demand(payload.get('mnpcDemand', DEFAULT_PAYLOAD['mnpcDemand']))) + ",",
            "\tstaticWorldLod = " + lua_literal(normalize_static_world_lod(payload.get('staticWorldLod', DEFAULT_PAYLOAD['staticWorldLod']))) + ",",
            "\tplayerJump = " + lua_literal(normalize_player_jump(payload.get('playerJump', DEFAULT_PAYLOAD['playerJump']))) + ",",
            "\tplayerSwimming = " + lua_literal(normalize_player_swimming(payload.get('playerSwimming', PLAYER_SWIMMING_DEFAULTS))) + ",",
            "\tdebugUi = " + lua_literal(normalize_debug_ui(payload.get('debugUi', DEFAULT_PAYLOAD['debugUi']))) + ",",
            "\tcharacterAnimations = table.freeze({",
            f"\t\tdeathPlaybackPercent = {float(animations['deathPlaybackPercent']):.12g},",
            f"\t\trevivePlaybackPercent = {float(animations['revivePlaybackPercent']):.12g},",
            "\t}),",
            "})",
            "",
        ]
        self.registry_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(self.registry_path, "\n".join(lines))

    def _write(self, payload: dict):
        self._validate(payload)
        self.manifest_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(self.manifest_path, json.dumps(payload, indent=2, ensure_ascii=False) + "\n")
        self._write_registry(payload)

    def _ensure(self):
        if not self.manifest_path.is_file():
            self._write(deepcopy(DEFAULT_PAYLOAD))
            return
        payload = self._read()
        changed = False
        for group, defaults in (("combat", DEFAULT_PAYLOAD["combat"]), ("characterAnimations", DEFAULT_PAYLOAD["characterAnimations"]), ("camera", DEFAULT_CAMERA)):
            if not isinstance(payload.get(group), dict):
                payload[group] = {}
                changed = True
            for key, value in defaults.items():
                if key not in payload[group]:
                    payload[group][key] = value
                    changed = True
        # M661: no spherical geometry is read or migrated.
        if 'socketRanges' in payload:
            del payload['socketRanges']
            changed = True
        for field in ('healthUi', 'npcOverhead', 'monsterAi', 'mnpcDemand', 'staticWorldLod', 'debugUi', 'worldStreaming', 'playerJump', 'playerSwimming', 'uiPresentation', 'socketRuntime', 'rotations', 'assetMechanics', 'flora', 'characterCreation'):
            if field not in payload:
                payload[field] = deepcopy(DEFAULT_PAYLOAD[field])
                changed = True
        normalized_swimming = normalize_player_swimming(payload['playerSwimming'])
        if normalized_swimming != payload['playerSwimming']:
            payload['playerSwimming'] = normalized_swimming
            changed = True
        normalized_mechanics = normalize_asset_mechanics(payload['assetMechanics'])
        if normalized_mechanics != payload['assetMechanics']:
            payload['assetMechanics'] = normalized_mechanics
            changed = True
        normalized_monster_ai = normalize_monster_ai(payload['monsterAi'])
        if normalized_monster_ai != payload['monsterAi']:
            payload['monsterAi'] = normalized_monster_ai
            changed = True
        normalized_demand = normalize_mnpc_demand(payload['mnpcDemand'])
        if normalized_demand != payload['mnpcDemand']:
            payload['mnpcDemand'] = normalized_demand
            changed = True
        normalized_static_lod = normalize_static_world_lod(payload['staticWorldLod'])
        if normalized_static_lod != payload['staticWorldLod']:
            payload['staticWorldLod'] = normalized_static_lod
            changed = True
        normalized_debug = migrate_debug_ui(payload['debugUi'])
        if normalized_debug != payload['debugUi']:
            payload['debugUi'] = normalized_debug
            changed = True
        for field in ('cameraPresets', 'activeCameraPreset'):
            if field not in payload:
                payload[field] = deepcopy(DEFAULT_PAYLOAD[field])
                changed = True
        # M710: retire independent monster level font; retain the authored name font.
        for profile in (payload['healthUi'].values() if isinstance(payload['healthUi'], dict) else ()):
            if isinstance(profile, dict) and isinstance(profile.get('monster'), dict):
                if 'levelSize' in profile['monster']:
                    del profile['monster']['levelSize']
                    changed = True
        # Upgrade older saved per-device HP profiles without changing authored values.
        normalized_health = normalize_health_ui(payload['healthUi'])
        if normalized_health != payload['healthUi']:
            payload['healthUi'] = normalized_health
            changed = True
        # Add newly introduced UI fields to both device profiles in existing
        # manifests without erasing player-authored offsets/fonts/timers.
        upgraded_ui = normalize_ui_presentation(payload['uiPresentation'], UI_PROFILE_DEFAULTS)
        if upgraded_ui != payload['uiPresentation']:
            payload['uiPresentation'] = upgraded_ui
            changed = True
        # Extend the existing scene contract without resetting authored camera views.
        creation = payload['characterCreation']
        old_materials = creation.get('materialChoices')
        if isinstance(old_materials, dict) and set(old_materials) == {'hair', 'eyes'}:
            creation['materialChoices'] = deepcopy(CREATION_DEFAULTS['materialChoices'])
            changed = True
        normalized_creation = normalize_character_creation({}, creation)
        if 'animations' not in creation:
            backup = self.manifest_path.with_name('options.json.pre-m505-'
                + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.bak')
            backup.write_bytes(self.manifest_path.read_bytes())
        if normalized_creation != payload['characterCreation']:
            payload['characterCreation'] = normalized_creation
            changed = True
        normalized_socket_runtime = normalize_socket_runtime(payload['socketRuntime'])
        if normalized_socket_runtime != payload['socketRuntime']:
            payload['socketRuntime'] = normalized_socket_runtime
            changed = True
        if changed:
            payload["schemaVersion"] = 1
            payload["project"] = "game1"
            self._write(payload)
        else:
            self._validate(payload)
            self._write_registry(payload)

    def snapshot(self) -> dict:
        payload = self._read()
        self._validate(payload)
        return payload

    def preview_camera(self, request: dict) -> dict:
        # Called ONLY from the authenticated local host agent through the
        # Studio plugin. Edits are transient until Save in Asset Manager.
        camera = normalize_camera(request)
        with self._debug_lock:
            self._camera_draft = camera
            self._camera_draft_at = time.time()
        return {'cameraDebugDraft':camera, 'cameraDebugDraftAt':self._camera_draft_at,
                'saved':False}

    def preview_health_ui(self, request: dict) -> dict:
        if not isinstance(request, dict) or set(request) != {'device', 'settings'}:
            raise ValueError('health UI draft requires device + settings')
        device = request['device']
        if device not in ('desktop', 'mobile'):
            raise ValueError('unknown health UI device')
        profile = normalize_health_profile(request['settings'], HEALTH_UI_DEFAULTS[device])
        with self._debug_lock:
            self._health_draft = {'device': device, 'settings': profile}
            self._health_draft_at = time.time()
        return {'saved': False, 'healthUiDebugDraftAt': self._health_draft_at}

    def preview_ui(self, request: dict) -> dict:
        if not isinstance(request, dict) or set(request) != {'device', 'settings'}:
            raise ValueError('UI draft requires device and settings')
        device = request['device']
        if device not in UI_PROFILE_DEFAULTS:
            raise ValueError('UI draft device unsupported')
        checked = normalize_ui_profile(request['settings'], UI_PROFILE_DEFAULTS[device])
        with self._debug_lock:
            self._ui_draft = {'device': device, 'settings': checked}
            self._ui_draft_at = time.time()
        return {'saved': False, 'uiPresentationDebugDraftAt': self._ui_draft_at}

    def authoring_options(self, payload: dict) -> dict:
        settings = effective_start_plot(payload)
        return {**payload, 'startPlot': settings,
                'starterItems': starter_items.normalize_starter_items(payload.get('starterItems', [])),
                'startPlotInherited': 'startPlot' not in payload,
                'startPlotChoices': start_plot_choices(self.root, settings['debugHouseSlug'])}

    def snapshot_with_debug(self) -> dict:
        payload = self.snapshot()
        with self._debug_lock:
            payload['cameraDebugDraft'] = deepcopy(self._camera_draft)
            payload['cameraDebugDraftAt'] = self._camera_draft_at
            payload['healthUiDebugDraft'] = deepcopy(self._health_draft)
            payload['healthUiDebugDraftAt'] = self._health_draft_at
            payload['uiPresentationDebugDraft'] = deepcopy(self._ui_draft)
            payload['uiPresentationDebugDraftAt'] = self._ui_draft_at
        return self.authoring_options(payload)

    def _standalone_hud(self):
        if self._atlases is None:
            return frozenset()
        from services.gameplay_icon_runtime import standalone_controls
        try:
            return standalone_controls(self._atlases)
        except (ValueError, OSError):
            # Keep unrelated HUD settings editable if the icon catalog cannot
            # prove that an active graphic supports a separate frame.
            return frozenset()

    def hud_controls_snapshot(self) -> dict:
        standalone = self._standalone_hud()
        with self._options_lock:
            return hud_control_settings.authoring_view(
                hud_control_settings.normalize_hud_controls(self._read().get('hudControls', {})), standalone)

    def update_hud_controls(self, request: dict) -> dict:
        if not isinstance(request, dict) or request.keys() != {'device', 'expected', 'settings'}:
            raise ValueError('HUD save requires device, expected settings, and new settings')
        device = request['device']
        expected = hud_control_settings.normalize_device(device, request['expected'], allow_stored_backing=True)
        settings = hud_control_settings.normalize_device(device, request['settings'], allow_stored_backing=True)
        standalone = self._standalone_hud()
        with self._options_lock:
            payload = self._read()
            profiles = hud_control_settings.normalize_hud_controls(payload.get('hudControls', {}))
            if profiles.get(device, {}) != expected:
                raise hud_control_settings.HudControlsConflict('This device profile changed. Reload saved settings and try again.')
            hud_control_settings.validate_backing_changes(expected, settings, standalone)
            if settings:
                profiles[device] = settings
            else:
                profiles.pop(device, None)
            profiles = hud_control_settings.normalize_hud_controls(profiles)
            if profiles:
                payload['hudControls'] = profiles
            else:
                payload.pop('hudControls', None)
            self._write(payload)
            return hud_control_settings.authoring_view(profiles, standalone)

    def update(self, request: dict) -> dict:
        with self._options_lock:
            return self._update(request)

    def _update(self, request: dict) -> dict:
        if 'hudControls' in request:
            raise ValueError('Save HUD settings per device in Interface / HUD Controls')
        payload = self._read()
        combat = request.get("combat")
        if isinstance(combat, dict):
            if "stateDurationSeconds" in combat:
                payload.setdefault("combat", {})["stateDurationSeconds"] = float(combat["stateDurationSeconds"])
            if "weaponBounceEnabled" in combat:
                payload.setdefault("combat", {})["weaponBounceEnabled"] = combat["weaponBounceEnabled"]
        animations = request.get("characterAnimations")
        if isinstance(animations, dict):
            for key in ("deathPlaybackPercent", "revivePlaybackPercent"):
                if key in animations:
                    payload.setdefault("characterAnimations", {})[key] = float(animations[key])
        if 'npcOverhead' in request:
            payload['npcOverhead'] = normalize_npc_overhead(request['npcOverhead'], payload.get('npcOverhead', NPC_OVERHEAD_DEFAULTS))
        if 'monsterAi' in request:
            payload['monsterAi'] = normalize_monster_ai(request['monsterAi'], payload.get('monsterAi', DEFAULT_PAYLOAD['monsterAi']))
        if 'staticWorldLod' in request:
            payload['staticWorldLod'] = normalize_static_world_lod(request['staticWorldLod'], payload.get('staticWorldLod'))
        if 'mnpcDemand' in request:
            payload['mnpcDemand'] = normalize_mnpc_demand(request['mnpcDemand'], payload.get('mnpcDemand', DEFAULT_PAYLOAD['mnpcDemand']))
        if 'flora' in request:
            next_flora = normalize_flora(request['flora'], payload.get('flora', FLORA_DEFAULTS))
            validate_residents(self.root, next_flora)
            payload['flora'] = next_flora
        if 'starterItems' in request:
            if 'starterItemsExpected' in request and starter_items.normalize_starter_items(
                    request['starterItemsExpected']) != starter_items.normalize_starter_items(payload.get('starterItems', [])):
                raise ValueError('Стартовый набор изменился. Обновите Options и повторите сохранение.')
            payload['starterItems'] = starter_items.checked_save(self.root, request['starterItems'])
        if 'startPlot' in request:
            base = effective_start_plot(payload)
            payload['startPlot'] = update_start_plot(self.root, request['startPlot'], base)
        if 'characterCreation' in request:
            payload['characterCreation'] = normalize_character_creation(request['characterCreation'],
                payload.get('characterCreation', CREATION_DEFAULTS))
        if 'assetMechanics' in request:
            payload['assetMechanics'] = normalize_asset_mechanics(request['assetMechanics'], payload.get('assetMechanics'))
        if 'rotations' in request:
            payload['rotations'] = normalize_rotations(request['rotations'],
                payload.get('rotations', ROTATION_DEFAULTS))
        if 'socketRuntime' in request:
            payload['socketRuntime'] = normalize_socket_runtime(request['socketRuntime'], payload.get('socketRuntime', DEFAULT_PAYLOAD['socketRuntime']))
        if 'socketRanges' in request:
            raise ValueError('Socket radii retired; author Activation, USE and AIM in Studio')
        if 'mobileUi' in request:
            payload['mobileUi'] = normalize_mobile_ui(request['mobileUi'], payload.get('mobileUi'))
        if 'uiPresentation' in request:
            payload['uiPresentation'] = normalize_ui_presentation(request['uiPresentation'],
                payload.get('uiPresentation', UI_PROFILE_DEFAULTS))
        if 'healthUi' in request:
            payload['healthUi'] = normalize_health_ui(request['healthUi'],
                                                       payload.get('healthUi', HEALTH_UI_DEFAULTS))
        if 'playerJump' in request:
            payload['playerJump'] = normalize_player_jump(request['playerJump'], payload.get('playerJump', DEFAULT_PAYLOAD['playerJump']))
        if 'playerSwimming' in request:
            payload['playerSwimming'] = normalize_player_swimming(request['playerSwimming'], payload.get('playerSwimming'))
        if 'worldStreaming' in request:
            payload['worldStreaming'] = normalize_world_streaming(
                request['worldStreaming'], payload.get('worldStreaming', DEFAULT_PAYLOAD['worldStreaming']))
        if 'debugUi' in request:
            payload['debugUi'] = normalize_debug_ui(request['debugUi'],
                                                    payload.get('debugUi', DEFAULT_PAYLOAD['debugUi']))
        if 'camera' in request:
            payload['camera'] = normalize_camera(request['camera'],base=payload.get('camera'))
            payload['activeCameraPreset'] = ''
        preset_action = request.get('cameraPresetAction')
        if preset_action:
            name = str(request.get('cameraPresetName') or '').strip()
            if not re.fullmatch(r'[\w .-]{1,40}',name):
                raise ValueError('camera preset name must be 1..40 safe characters')
            presets = payload.setdefault('cameraPresets',[])
            found = next((row for row in presets if row['name'] == name),None)
            if preset_action == 'save':
                if not found and len(presets) >= 32:
                    raise ValueError('camera preset limit 32 reached')
                if found: found['settings'] = deepcopy(payload['camera'])
                else: presets.append({'name':name,'settings':deepcopy(payload['camera'])})
                payload['activeCameraPreset'] = name
            elif preset_action == 'apply':
                if not found: raise ValueError('camera preset not found')
                payload['camera'] = normalize_camera(found['settings'])
                payload['activeCameraPreset'] = name
            elif preset_action == 'delete':
                if not found: raise ValueError('camera preset not found')
                presets.remove(found)
                if payload.get('activeCameraPreset') == name: payload['activeCameraPreset'] = ''
            else:
                raise ValueError('unknown camera preset action')
        self._write(payload)
        return payload
