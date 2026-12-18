"""Read roles and set authored guide destinations."""


def read(path, sources):
    if path != '/api/quest-dialogs':
        return None
    try:
        return 200, sources['quest_dialogs'].snapshot()
    except (OSError, ValueError, KeyError, TypeError) as error:
        return 500, {'error': str(error)}


def write(path, body, deps):
    if path not in ('/api/quest-dialogs/destination', '/api/quest-dialogs/route/open', '/api/quest-dialogs/route/save', '/api/quest-dialogs/shop/save', '/api/quest-dialogs/bindings/save'):
        return None
    try:
        catalog = deps['quest_dialogs']
        payload = body()
        if path.endswith('/open'):
            return 200, catalog.open_route(payload['quest'])
        if path.endswith('/save'):
            if path.endswith('/shop/save'):
                return 200, catalog.save_shop(payload)
            if path.endswith('/bindings/save'):
                return 200, catalog.save_bindings(payload)
            return 200, catalog.save_route(payload)
        return 200, catalog.save_destination(payload)
    except (ValueError, KeyError, TypeError, RuntimeError) as error:
        return 400, {'error': str(error)}
    except OSError as error:
        return 500, {'error': str(error)}
