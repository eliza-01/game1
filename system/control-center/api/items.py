"""Transport-neutral item template API."""


def read(parsed, sources):
    if parsed.path != '/api/items':
        return None
    try:
        return 200, sources['items'].snapshot()
    except (ValueError, OSError) as exc:
        return 500, {'error': str(exc)}


def write(path, body, deps):
    if path != '/api/items':
        return None
    try:
        return 200, deps['items'].save(body())
    except (ValueError, TypeError) as exc:
        return 400, {'error': str(exc)}
    except OSError as exc:
        return 500, {'error': f'Item save/export failed; refresh catalog before retrying: {exc}'}
