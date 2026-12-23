"""Read roles and set authored guide destinations."""

from services.quest_drafts import AUTHORING_CAPABILITIES


def read(path, sources):
    if path not in ('/api/quest-dialogs', '/api/quest-dialogs/drafts'):
        return None
    try:
        if path.endswith('/drafts'):
            drafts = sources['quest_dialogs'].drafts
            return 200, {**sources['quest_dialogs'].authoring_drafts(), 'references': drafts.references(),
                         'authoringCapabilities': AUTHORING_CAPABILITIES.copy()}
        return 200, sources['quest_dialogs'].snapshot()
    except (OSError, ValueError, KeyError, TypeError) as error:
        return 500, {'error': str(error)}


def write(path, body, deps):
    if path not in ('/api/quest-dialogs/buffer/save', '/api/quest-dialogs/buffer-bindings/save', '/api/quest-dialogs/shop/save', '/api/quest-dialogs/bindings/save', '/api/quest-dialogs/draft/save', '/api/quest-dialogs/draft/delete', '/api/quest-dialogs/draft/activate', '/api/quest-dialogs/draft/apply', '/api/quest-dialogs/catalog/rollback', '/api/quest-dialogs/catalog/remove', '/api/quest-dialogs/catalog/restore', '/api/quest-dialogs/roles/save', '/api/quest-dialogs/roles/assign'):
        return None
    try:
        catalog = deps['quest_dialogs']
        payload = body()
        if path.endswith('/roles/save'):
            return 200, catalog.save_role(payload)
        if path.endswith('/roles/assign'):
            return 200, catalog.assign_role(payload)
        if path.endswith('/catalog/remove'):
            return 200, catalog.set_quest_available(payload, available=False)
        if path.endswith('/catalog/restore'):
            return 200, catalog.set_quest_available(payload, available=True)
        if path.endswith('/catalog/rollback'):
            return 200, catalog.restore_previous_quest(payload)
        if path.endswith('/draft/apply'):
            return 200, catalog.apply_quest_draft(payload)
        if path.endswith('/draft/activate'):
            return 200, catalog.activate_quest(payload)
        if path.endswith('/draft/delete'):
            return 200, catalog.drafts.delete(payload)
        if path.endswith('/save'):
            if path.endswith('/draft/save'):
                if isinstance(payload, dict) and 'catalogRevision' in payload:
                    return 200, catalog.save_quest_draft(payload)
                return 200, catalog.drafts.save(payload)
            if path.endswith('/shop/save'):
                return 200, catalog.save_shop(payload)
            if path.endswith('/bindings/save'):
                return 200, catalog.save_bindings(payload)
            if path.endswith('/buffer/save'):
                return 200, catalog.save_buffer(payload)
            if path.endswith('/buffer-bindings/save'):
                return 200, catalog.save_buffer_bindings(payload)
        return 400, {'error': 'Unknown NPC operation'}
    except (ValueError, KeyError, TypeError, RuntimeError) as error:
        return 400, {'error': str(error)}
    except OSError as error:
        return 500, {'error': str(error)}
