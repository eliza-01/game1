"""One-time storage migration of monster profile references; runtime uses canonical IDs only."""
from copy import deepcopy
import re

_OLD = re.compile(r'monster_([0-9]{3})\Z')
_NEW = re.compile(r'monster_([0-9]{4})\Z')

def migration_id(value):
    if not isinstance(value, str):
        raise ValueError('Invalid monster profile ID')
    match = _OLD.fullmatch(value) or _NEW.fullmatch(value)
    if not match or int(match[1]) < 1:
        raise ValueError('Invalid monster profile ID: ' + value)
    return f'monster_{int(match[1]):04d}'

def migrate_balance(data):
    result = deepcopy(data)
    for row in result['monsters']:
        row['id'] = migration_id(row['id'])
    if len({r['id'] for r in result['monsters']}) != len(result['monsters']):
        raise ValueError('Duplicate monster profile after migration')
    for key in ('monsterModels', 'monsterLoot', 'monsterDebuffs'):
        current = result[key]
        updated = {migration_id(k):v for k,v in current.items()}
        if len(current) != len(updated):
            raise ValueError('Duplicate monster reference in ' + key)
        result[key] = updated
    return result

def migrate_spawns(data, identities, now):
    result = deepcopy(data)
    for row in result['records'].values():
        old = row.get('balanceId')
        if old is not None:
            if old not in identities:
                raise ValueError('Unknown spawn profile: ' + str(old))
            if identities[old] != old:
                row['balanceId'] = identities[old]
                row['updatedAtUtc'] = now
                # A recorded fingerprint of old data must not be reported as current.
                row.pop('studioSync', None)
    return result

def migrate_quest_targets(data, identities):
    """Only objective target references, never prose, IDs of quests, or version counters."""
    result = deepcopy(data)
    count = 0
    def visit(value):
        nonlocal count
        if isinstance(value, dict):
            if value.get('type') == 'kill' and value.get('targetId') in identities:
                old = value['targetId']
                value['targetId'] = identities[old]
                count += old != value['targetId']
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(result)
    if count:
        result['revision'] += 1
    return result, count
