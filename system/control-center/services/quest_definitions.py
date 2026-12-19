"""Compile independently activated quests; preserve draft and navigation data."""

import json

from .shop_exchange_contract import ownership, quantity


SUPPORTED_OBJECTIVES = frozenset({'kill', 'obtain', 'talk'})


def world_references(root):
    """Use authored spawns, not models or visual stand-ins, for quest targets."""
    manifests = root / 'assets/manifests'

    def load(name):
        return json.loads((manifests / name).read_text(encoding='utf-8'))

    npc_catalog = load('npc-spawns.json')
    npc_assets = {row['slug'] for row in load('npcs.json')['items'] if row.get('status') == 'PUBLISHED'}
    npc_placements = {row.get('npcDefinitionId') for row in npc_catalog['records'].values()
                      if row.get('enabled', True) is True}
    npcs = [{'id': key, 'name': row.get('name') or row.get('assetSlug') or key,
             'placed': key in npc_placements and row.get('assetSlug') in npc_assets}
            for key, row in sorted(npc_catalog['npcDefinitions'].items())]

    monster_placements = {row.get('balanceId') or row.get('monsterSlug')
                          for row in load('monster-spawns.json')['records'].values()
                          if row.get('enabled', True) is True and row.get('maxAlive', 1) > 0}
    balance = json.loads((root / 'config/balance/gameplay.json').read_text(encoding='utf-8'))
    models = [{'id': row['slug'], 'name': row.get('name_ru') or row['slug'],
               'placed': row['slug'] in monster_placements and row.get('status') == 'PUBLISHED'}
              for row in load('monsters.json')['items']]
    # Keep old slug references editable. Balance-backed spawns always use their own ID.
    targets = {row['id']: row for row in models}
    for row in balance['monsters']:
        key = row['id']
        targets[key] = {'id': key, 'name': row.get('nameRu') or row.get('nameEn') or key,
                        'placed': key in monster_placements}
    monsters = sorted(targets.values(), key=lambda row: (not row['placed'], row['name'].casefold(), row['id']))
    return {'npcs': npcs, 'monsters': monsters}


def validate_quest_mode(root):
    options = json.loads((root / 'assets/manifests/options.json').read_text(encoding='utf-8'))
    if options.get('characterCreation', {}).get('enabled') is not False:
        raise ValueError('Этот режим квестов работает в обычной сессии без сохранённых персонажей.')


def canonical_definition(definition):
    # Historical active records may have a cached title. Ignore it when comparing
    # stored immutable versions; do not rewrite an existing active definition.
    if definition.get('completionMode') == 'instant':
        return {key: value for key, value in definition.items() if key not in ('title', 'authorTitle')}
    return definition


def present_instant_title(title, definition):
    clean = title.strip() if isinstance(title, str) else ''
    if not 1 <= len(clean) <= 160:
        raise ValueError('Укажите название для реплики в игре (до 160 символов).')
    offer = definition.get('dialogs', {}).get('offer', '')
    if ' '.join(clean.split()).casefold() == ' '.join(offer.split()).casefold():
        raise ValueError('Название в игре должно отличаться от реплики NPC.')
    return {'title': clean}


def compile_definition(draft, references, projection):
    """Compile a saved, validated draft into an immutable runtime version."""
    if projection.get('schemaVersion') != 2:
        raise ValueError('Активация требует актуального реестра Items.')
    npcs = {row['id']: row for row in references['npcs']}
    monsters = {row['id']: row for row in references['monsters']}
    items = {row['id']: row for row in projection['items']}
    for field, role in (('giverNpcId', 'Выдающий NPC'), ('turnInNpcId', 'NPC сдачи')):
        if not npcs.get(draft[field], {}).get('placed'):
            raise ValueError(f'{role}: выберите NPC, который включён и размещён на карте.')
    if not draft['dialogs']['offer'].strip():
        raise ValueError('Добавьте начальную реплику NPC, чтобы игрок увидел предложение квеста.')
    objectives = []
    for index, row in enumerate(draft['objectives'], 1):
        kind = row['type']
        if kind not in SUPPORTED_OBJECTIVES:
            raise ValueError(f'Этап {index}: старое условие «Иметь предмет» нельзя активировать. Для новых добытых предметов выберите «Получить предмет».')
        if kind == 'obtain' and 'items' in row:
            if any(not quantity(item['count']) or not ownership(items.get(item['itemId']))
                   for item in row['items']):
                raise ValueError(f'Этап {index}: выберите доступные инвентарные предметы и количества от 1 до 1000000.')
            objectives.append(row)
            continue
        if not quantity(row['count']):
            raise ValueError(f'Этап {index}: количество должно быть от 1 до 1000000.')
        if kind == 'kill' and not monsters.get(row['targetId'], {}).get('placed'):
            raise ValueError(f'Этап {index}: выберите существо с включённым спавном на карте.')
        if kind == 'obtain' and not ownership(items.get(row['itemId'])):
            raise ValueError(f'Этап {index}: выберите доступный инвентарный предмет из Items.')
        if kind == 'talk':
            if not npcs.get(row['targetId'], {}).get('placed'):
                raise ValueError(f'Этап {index}: собеседник должен быть включён и размещён на карте.')
            if row['count'] != 1 or not row.get('dialogText', '').strip():
                raise ValueError(f'Этап {index}: укажите одну беседу и заполните реплику NPC.')
            if 'itemActions' in row:
                if any(row['itemActions'].values()):
                    raise ValueError(f'Этап {index}: действия с предметами сохраняются в черновике, но ещё не работают в игре.')
                row = {key: value for key, value in row.items() if key != 'itemActions'}
        objectives.append(row)
    instant = draft.get('completionMode') == 'instant'
    if instant and (draft.get('startItems') or objectives or draft['giverNpcId'] != draft['turnInNpcId']
                    or any(draft['dialogs'][key].strip() for key in ('active', 'ready', 'completed'))):
        raise ValueError('Диалог с выдачей не может содержать цели, другого NPC или дополнительные реплики.')
    if not objectives and not instant:
        raise ValueError('Добавьте хотя бы одну промежуточную цель для активации.')
    if draft['rewards']['gold'] or draft['rewards']['xp']:
        raise ValueError('Уберите старые числовые награды перед активацией. Золото можно добавить как предмет; опыт пока не выдаётся.')
    rewards = draft['rewards']['items']
    if instant and not rewards:
        raise ValueError('Добавьте хотя бы один предмет, который NPC выдаст игроку.')
    for row in draft.get('startItems', []) + rewards:
        item = items.get(row['itemId'])
        limit = item.get('maxStack') if item else None
        if ownership(item) != 'stack' or not quantity(limit) or not quantity(row['count']):
            raise ValueError(f'Предмет выдачи #{row["itemId"]} должна быть активным стакающимся предметом из Items.')
    return canonical_definition({**draft, 'version': 1, 'objectives': objectives, 'rewards': {'items': rewards}})
