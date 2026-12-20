"""Validation and one recoverable previous snapshot for a replaced authored quest."""
from . import quest_definitions
from .item_catalog import ItemCatalog


def context(root):
    quest_definitions.validate_quest_mode(root)
    return quest_definitions.world_references(root), ItemCatalog(root).load()


def compile_replacement(draft, live, presentation, references, items):
    candidate = quest_definitions.compile_definition(draft, references, items)
    # A content edit is not itself a schema upgrade. Keep compatibility with
    # the current row unless the compiler actually requires a newer feature.
    candidate['version'] = max(candidate['version'], live['version'])
    if candidate.get('completionMode') != 'instant':
        return candidate, None
    if live.get('completionMode') == 'instant':
        title = presentation.get('title') if presentation else None
    else:
        title = draft.get('authorTitle')
    return candidate, quest_definitions.present_instant_title(title, candidate) if title else None


def equivalent(old, title, candidate, candidate_title):
    return quest_definitions.canonical_definition(old) == candidate and title == candidate_title


def validate_recovery(definition, root, references, items):
    """Check current dependencies without re-authoring or rewriting the saved row."""
    if type(definition.get('version')) is not int or definition['version'] not in (1, 2):
        raise ValueError('Сохранённая версия квеста не поддерживается игрой.')
    quest_definitions.validate_quest_mode(root)
    validation = {**definition,
                  'turnInNpcId': definition.get('turnInNpcId', definition.get('giverNpcId')),
                  'dialogs': {**dict.fromkeys(('offer','active','ready','completed'), ''),
                              **definition.get('dialogs', {})},
                  'rewards': {'items': definition.get('rewards', {}).get('items', []), 'gold': 0, 'xp': 0}}
    candidate = quest_definitions.compile_definition(validation, references, items)
    if candidate['version'] > definition['version']:
        raise ValueError('Сохранённая версия несовместима с текущим игровым каталогом.')


def describe_drafts(root, drafts, data):
    active = data.get('questDefinitions', {})
    linked = [draft for draft in drafts if draft['id'] in active]
    if not linked:
        return {}
    try:
        refs, items = context(root)
    except (OSError, ValueError, KeyError, TypeError) as error:
        return {draft['id']: {'state': 'blocked', 'reason': str(error)} for draft in linked}
    titles = data.get('questPresentation', {})
    states = {}
    for draft in linked:
        ident = draft['id']
        live, title = active[ident], titles.get(ident)
        try:
            candidate, candidate_title = compile_replacement(draft, live, title, refs, items)
        except (OSError, ValueError, KeyError, TypeError) as error:
            states[ident] = {'state': 'blocked', 'reason': str(error)}
        else:
            states[ident] = {'state': 'same' if equivalent(live, title, candidate, candidate_title) else 'different'}
    return states
