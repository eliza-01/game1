"""Transport-neutral item template API."""
from services.economy_catalog import CatalogChanged


def read(parsed, sources):
    if parsed.path != '/api/items':
        return None
    try:
        return 200, sources['items'].snapshot()
    except (ValueError, OSError, RuntimeError) as exc:
        return 500, {'error': str(exc)}


def write(path, body, deps):
    operation = {'/api/items': 'save', '/api/items/model': 'bind_model',
                 '/api/items/publish': 'publish', '/api/items/retire': 'retire'}.get(path)
    if not operation:
        return None
    try:
        return 200, getattr(deps['items'], operation)(body())
    except CatalogChanged as exc:
        return (409 if operation == 'bind_model' else 400), {'error': str(exc)}
    except (ValueError, TypeError) as exc:
        return 400, {'error': str(exc)}
    except (OSError, RuntimeError) as exc:
        return 500, {'error': f'Item save/export failed; refresh catalog before retrying: {exc}'}
