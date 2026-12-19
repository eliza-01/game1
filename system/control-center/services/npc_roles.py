"""Localized presentation attached to a placed NPC, independent of its existing interactions."""
from collections import Counter
import hashlib
import json
import re
from uuid import uuid4

ROLE_ID = re.compile(r'^[a-z][a-z0-9_]{0,59}$')
SPAWN_ID = re.compile(r'^spawn-[a-z0-9-]{12,64}$')
WORDS = ('nameEn', 'nameRu', 'titleEn', 'titleRu')


def valid_role_id(value):
    return isinstance(value, str) and ROLE_ID.fullmatch(value) is not None


def read_placements(root):
    path = root / 'assets/manifests/npc-spawns.json'
    if not path.is_file():
        return None   # Legacy/smaller repo fixtures may not mount the spawn data.
    return json.loads(path.read_text(encoding='utf-8'))


def placement_revision(record):
    encoded = json.dumps(record, sort_keys=True, ensure_ascii=False, separators=(',', ':')).encode()
    return hashlib.sha256(encoded).hexdigest()


def legacy_behaviors(data, placed):
    if placed is None:
        return {}
    # Do not let a new/recreated placement inherit behavior authored for the old one.
    candidates = {key: row.get('npcDefinitionId') for key, row in placed.get('records', {}).items()
                  if row.get('enabled') is not False and row.get('inheritLegacyDialog') is not False}
    usages = Counter(candidates.values())
    assignments, roles = data.get('assignments', {}), data.get('roles', {})
    return {key: role_id for key, definition in candidates.items() if usages[definition] == 1
            if (role_id := assignments.get(definition)) in roles}


def placement_views(data, placed, behavior):
    if placed is None:
        return [], {}
    records = placed.get('records', {})
    roles, definitions = data.get('roles', {}), placed.get('npcDefinitions', {})
    rows, by_definition = [], {}
    usages = Counter(record.get('npcDefinitionId') for record in records.values() if record.get('enabled') is not False)
    for spawn_id, record in sorted(records.items()):
        definition_id = record.get('npcDefinitionId')
        definition = definitions.get(definition_id, {})
        slug = record.get('monsterSlug') or definition.get('assetSlug') or ''
        behavior_id = behavior.get(spawn_id)
        role_id = record.get('roleId', behavior_id)
        known = role_id if isinstance(role_id, str) and role_id in roles else None
        enabled = record.get('enabled') is not False
        if known and enabled and usages[definition_id] == 1:
            by_definition[definition_id] = known
        rows.append({'spawnId': spawn_id, 'revision': placement_revision(record), 'definitionId': definition_id,
                     'assetSlug': slug, 'assetNameKey': 'actors.' + slug if slug else '', 'nameOverride': definition.get('name') or '',
                     'roleId': known, 'hasExplicitRole': 'roleId' in record, 'behaviorRoleId': behavior_id,
                     'enabled': enabled, 'mapKey': record.get('mapKey') or '',
                     'position': {axis: record.get('position', {}).get(axis) for axis in ('x', 'y', 'z')}})
    return rows, by_definition


def _check_revision(data, payload, expected_fields):
    if not isinstance(payload, dict) or set(payload) != expected_fields:
        raise ValueError('Некорректная форма назначения роли.')
    if type(payload['revision']) is not int or payload['revision'] != data['revision']:
        raise ValueError('Каталог изменился. Обновите список ролей.')


def _phrase(value, label):
    if not isinstance(value, str):
        raise ValueError(f'{label}: ожидается текст.')
    value = value.strip()
    if (len(value) > 80 or any(ord(char) < 32 or ord(char) == 127 for char in value)
            or re.search(r'{[a-z_][a-z0-9_]*}', value)):
        raise ValueError(f'{label}: одна строка до 80 символов, без шаблонных подстановок.')
    return value


def prepare_edit(data, payload):
    _check_revision(data, payload, {'revision', 'roleId', *WORDS})
    role_id = payload['roleId']
    roles = data.get('roles', {})
    if role_id is None:
        role_id = 'r_' + uuid4().hex
    elif not valid_role_id(role_id) or role_id not in roles:
        raise ValueError('Роль не найдена. Обновите список.')
    name_en, name_ru, title_en, title_ru = (_phrase(payload[key], label) for key, label in zip(
        WORDS, ('Имя EN', 'Имя RU', 'Титул EN', 'Титул RU')))
    if not name_en:
        raise ValueError('Укажите имя на английском: оно используется, если перевода нет.')
    if title_ru and not title_en:
        raise ValueError('Если нужен титул, укажите его английский вариант.')
    # The catalog already holds behavior on old roles. Keep all their other fields.
    prefix = 'actors.npc_role_' + role_id
    role = {**roles.get(role_id, {}), 'nameKey': prefix + '_name', 'titleKey': prefix + '_title' if title_en else ''}
    labels = {role['nameKey']: {'en-us': name_en, 'ru-ru': name_ru}}
    if title_en:
        labels[role['titleKey']] = {'en-us': title_en, 'ru-ru': title_ru}
    return role_id, labels, role


def prepare_assignment(data, payload):
    _check_revision(data, payload, {'revision', 'spawnId', 'spawnRevision', 'roleId'})
    role_id, spawn_id, revision = (payload[key] for key in ('roleId', 'spawnId', 'spawnRevision'))
    if role_id is not None and (not valid_role_id(role_id) or role_id not in data.get('roles', {})):
        raise ValueError('Роль не найдена. Обновите список.')
    if not isinstance(spawn_id, str) or not SPAWN_ID.fullmatch(spawn_id):
        raise ValueError('Выберите размещённого NPC.')
    if not isinstance(revision, str) or not re.fullmatch(r'[a-f0-9]{64}', revision):
        raise ValueError('Обновите список размещённых NPC.')
    return role_id if role_id is not None else False, spawn_id, revision

