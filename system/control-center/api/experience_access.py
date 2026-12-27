"""Central Experience access endpoints."""
from services import experience_access
from opencloud_assets import OpenCloudAssetError


def read(path, deps):
    if path != '/api/experience-access':
        return None
    try:
        return 200, experience_access.snapshot(deps)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError) as exc:
        return 400, {'error':str(exc)}


def write(path, body, deps):
    if path not in ('/api/experience-access/settings','/api/experience-access/grant'):
        return None
    try:
        data = body()
        if path.endswith('/settings'):
            deps['sounds'].permissions.save(data)
            return 200, experience_access.snapshot(deps)
        return 200, experience_access.grant(deps, data)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, OpenCloudAssetError) as exc:
        return 400, {'error':str(exc)}
