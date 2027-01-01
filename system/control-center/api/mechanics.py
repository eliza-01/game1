"""Mechanics catalog, allowlisted source reading and validated tuning authoring."""
from pathlib import Path
from urllib.parse import parse_qs

from mechanics.catalog import snapshot, permitted_source
from mechanics import settings as fireplace_settings, gathering, wood_carry, fishing, enchant, day_night, ore, entrances

PROJECT_ROOT = Path(__file__).resolve().parents[3]
MAX_SOURCE_BYTES = 256_000


def route(parsed):
    if parsed.path == '/api/mechanics/entrances-settings':
        try: return 200, {'settings': entrances.load(), 'limits': entrances.LIMITS}
        except (ValueError,OSError) as error: return 500, {'error': str(error)}
    if parsed.path == '/api/mechanics/day-night-settings':
        try: return 200, day_night.snapshot()
        except (ValueError,OSError) as error: return 500, {'error':str(error)}
    if parsed.path == '/api/mechanics/enchant-presets':
        try: return 200,enchant.snapshot()
        except (ValueError,OSError) as error: return 500,{'error':str(error)}
    if parsed.path == '/api/mechanics/fishing-settings':
        try: return 200, {'settings':fishing.load(),'limits':fishing.LIMITS,'animationTiming':fishing.animation_timing(),'catchTable':fishing.catch_table()}
        except (ValueError,OSError) as error: return 500, {'error':str(error)}
    if parsed.path == '/api/mechanics':
        return 200, snapshot()
    if parsed.path == '/api/mechanics/wood-carry-settings':
        try:
            return 200, {'settings': wood_carry.load(), 'limits': wood_carry.LIMITS}
        except (ValueError, OSError) as error:
            return 500, {'error': str(error)}
    if parsed.path == '/api/mechanics/ore-settings':
        try: return 200, {'settings':ore.load(),'limits':ore.LIMITS}
        except (ValueError,OSError) as error: return 500, {'error':str(error)}
    if parsed.path == '/api/mechanics/gathering-settings':
        try:
            return 200, {'settings': gathering.load(), 'limits': gathering.LIMITS}
        except (ValueError, OSError) as error:
            return 500, {'error': str(error)}
    if parsed.path == '/api/mechanics/fireplace-settings':
        try:
            return 200, {'settings': fireplace_settings.load(),
                         'limits': fireplace_settings.FIELD_LIMITS,
                         'attachmentScaleLimits': fireplace_settings.SCALE_LIMITS}
        except (ValueError, OSError) as error:
            return 500, {'error': f'Fireplace settings cannot be read: {error}'}
    if parsed.path != '/api/mechanics/source':
        return None
    query = parse_qs(parsed.query)
    item = (query.get('item') or [''])[0]
    source = (query.get('source') or [''])[0]
    selected = permitted_source(item, source)
    if not selected:
        return 404, {'error': 'mechanics source not found'}
    relative_path, title = selected
    path = (PROJECT_ROOT / relative_path).resolve()
    if not path.is_relative_to(PROJECT_ROOT.resolve()) or not path.is_file():
        return 404, {'error': 'mechanics source unavailable'}
    if path.stat().st_size > MAX_SOURCE_BYTES:
        return 413, {'error': 'mechanics source too large'}
    try:
        content = path.read_text(encoding='utf-8')
    except (UnicodeError, OSError):
        return 500, {'error': 'mechanics source cannot be read'}
    return 200, {'item': item, 'source': source, 'title': title,
                 'path': relative_path, 'content': content}


def write(path, body, _deps):
    if path == '/api/mechanics/entrances-settings':
        try:
            payload=body()
            if not isinstance(payload,dict): raise ValueError('Settings payload must be an object')
            return 200, {'settings':entrances.save(payload.get('settings'),payload.get('expected')),'studioSyncRequired':True}
        except ValueError as error: return (409 if 'changed elsewhere' in str(error) else 400), {'error':str(error)}
        except OSError as error: return 500, {'error':str(error)}
    if path == '/api/mechanics/day-night-settings':
        try:
            payload=body()
            if not isinstance(payload,dict):raise ValueError("Settings payload must be an object")
            return 200,day_night.save(payload.get("settings"),payload.get("expected"))
        except ValueError as error:return (409 if "changed elsewhere" in str(error) else 400),{"error":str(error)}
        except OSError as error:return 500,{"error":str(error)}
    if path == '/api/mechanics/enchant-presets':
        try: return 200,enchant.mutate(body())
        except ValueError as error: return (409 if 'changed elsewhere' in str(error) else 400),{'error':str(error)}
        except OSError as error: return 500,{'error':str(error)}
    if path == '/api/mechanics/fishing-settings':
        try:
            payload=body()
            if not isinstance(payload,dict): raise ValueError('settings payload must be an object')
            return 200, {'settings':fishing.save(payload.get('settings'),payload.get('expected')),'studioSyncRequired':True}
        except ValueError as error: return (409 if 'changed elsewhere' in str(error) else 400), {'error':str(error)}
        except OSError as error: return 500, {'error':str(error)}
    if path == '/api/mechanics/wood-carry-settings':
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('settings payload must be an object')
            saved = wood_carry.save(payload.get('settings'), payload.get('expected'))
            return 200, {'settings': saved, 'studioSyncRequired': True}
        except ValueError as error:
            return (409 if 'changed elsewhere' in str(error) else 400), {'error': str(error)}
        except OSError as error:
            return 500, {'error': str(error)}
    if path == '/api/mechanics/ore-settings':
        try:
            payload=body()
            if not isinstance(payload,dict): raise ValueError('Settings payload must be an object')
            return 200, {'settings':ore.save(payload.get('settings'),payload.get('expected')),'studioSyncRequired':True}
        except ValueError as error: return (409 if 'changed elsewhere' in str(error) else 400), {'error':str(error)}
        except OSError as error: return 500, {'error':str(error)}
    if path == '/api/mechanics/gathering-settings':
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('settings payload must be an object')
            saved = gathering.save(payload.get('settings'), payload.get('expected'))
            return 200, {'settings': saved, 'studioSyncRequired': True}
        except ValueError as error:
            return (409 if 'changed elsewhere' in str(error) else 400), {'error': str(error)}
        except OSError as error:
            return 500, {'error': str(error)}
    if path != '/api/mechanics/fireplace-settings':
        return None
    try:
        payload = body()
        if not isinstance(payload, dict):
            raise ValueError('settings payload must be an object')
        saved = fireplace_settings.save(payload.get('settings'), payload.get('expected'))
        return 200, {'settings': saved, 'studioSyncRequired': True}
    except ValueError as error:
        return (409 if 'changed elsewhere' in str(error) else 400), {'error': str(error)}
    except (OSError, TypeError) as error:
        return 500, {'error': f'Fireplace settings cannot be saved: {error}'}
