"""Transport-neutral skill catalog API."""

def read(parsed, sources):
    if parsed.path != '/api/skills':
        return None
    try:
        return 200, sources['skills'].authoring_snapshot()
    except (ValueError, OSError, RuntimeError) as exc:
        return 500, {'error': str(exc)}


def write(path, body, deps):
    if path != '/api/skills':
        return None
    try:
        catalog = deps['skills']
        return 200, catalog.authoring_snapshot(catalog.save(body()))
    except (ValueError, TypeError) as exc:
        return 400, {'error': str(exc)}
    except (OSError, RuntimeError) as exc:
        return 500, {'error': 'Save or export failed; refresh before retrying: ' + str(exc)}
