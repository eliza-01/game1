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


def _validate_exchange_rows(rows, items, source, *, take=False):
    uses_instances = False
    for row in rows:
        ident = row['itemId']
        template = items.get(ident)
        kind = ownership(template)
        max_stack = template.get('maxStack') if template else None
        if not kind or not quantity(max_stack) or (kind == 'instance' and max_stack != 1):
            raise ValueError(f'{source}: предмет #{ident} не поддерживается инвентарём. Проверьте Items.')
        if take and kind != 'stack':
            raise ValueError(f'{source}: пока можно забирать только складываемые предметы (#{ident}). Инструменты и оружие можно выдавать.')
        # Same session bag as NPC Shop. It cannot fit more than 30 full stacks,
        # even when completely empty. The transaction checks actual capacity.
        if not quantity(row['count']) or row['count'] > 30 * max_stack:
            raise ValueError(f'{source}: количество предмета #{ident} не помещается даже в пустую сумку.')
        uses_instances |= kind == 'instance'
    return uses_instances


def compile_definition(draft, references, projection):
    """Compile a saved, validated draft into an immutable runtime version."""
    if projection.get('schemaVersion') != 2:
        raise ValueError('Активация требует актуального реестра Items.')
    npcs = {row['id']: row for row in references['npcs']}
    monsters = {row['id']: row for row in references['monsters']}
    items = {row['id']: row for row in projection['items']}
    terminal = draft['objectives'][-1] if draft['objectives'] and draft['objectives'][-1].get('endsQuest') else None
    turn_in = terminal['targetId'] if terminal else draft['turnInNpcId']
    for ident, role in ((draft['giverNpcId'], 'Выдающий NPC'), (turn_in, 'NPC сдачи')):
        if not npcs.get(ident, {}).get('placed'):
            raise ValueError(f'{role}: выберите NPC, который включён и размещён на карте.')
    if not draft['dialogs']['offer'].strip():
        raise ValueError('Добавьте начальную реплику NPC, чтобы игрок увидел предложение квеста.')
    objectives = []
    exchange_v2 = bool(terminal)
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
            if row.get('endsQuest') and (row is not terminal or row['endsQuest'] is not True):
                raise ValueError(f'Этап {index}: завершать квест может только последний диалог.')
            if 'itemActions' in row:
                actions = row['itemActions']
                if actions.get('require'):
                    raise ValueError(f'Этап {index}: удалите старое условие «Попросить». Оно не будет выполнено в игре.')
                validated = {}
                for key, label in (('take', 'Забрать'), ('give', 'Выдать')):
                    if actions.get(key):
                        _validate_exchange_rows(actions[key], items, f'Этап {index} · {label}', take=key=='take')
                        validated[key] = actions[key]
                row = {key: value for key, value in row.items() if key != 'itemActions'}
                if validated:
                    row['itemActions'] = validated
                    exchange_v2 = True
        objectives.append(row)
    instant = draft.get('completionMode') == 'instant'
    if instant and (draft.get('startItems') or draft.get('startTakeItems') or objectives or draft['giverNpcId'] != turn_in
                    or any(draft['dialogs'][key].strip() for key in ('active', 'ready', 'completed'))):
        raise ValueError('Диалог с выдачей не может содержать цели, другого NPC или дополнительные реплики.')
    if not objectives and not instant:
        if not (draft['rewards']['items'] or draft.get('finishTakeItems')
                or any(draft['dialogs'][key].strip() for key in ('ready', 'completed'))):
            raise ValueError('Опишите финал: добавьте реплику, обмен или цель.')
        exchange_v2 = True
    if draft['rewards']['gold'] or draft['rewards']['xp']:
        raise ValueError('Уберите старые числовые награды перед активацией. Золото можно добавить как предмет; опыт пока не выдаётся.')
    rewards = draft['rewards']['items']
    if instant and not (rewards or draft.get('finishTakeItems')):
        raise ValueError('Добавьте хотя бы один предмет, который NPC заберёт или выдаст.')
    start_take = draft.get('startTakeItems', [])
    finish_take = draft.get('finishTakeItems', [])
    if terminal and (rewards or finish_take):
        raise ValueError('Перенесите предметы отдельного финала в последний диалог. При завершении в этапе работает только его обмен.')
    for rows, label, take in ((start_take, 'Начало · Забрать', True), (draft.get('startItems', []), 'Начало · Выдать', False),
                              (finish_take, 'Завершение · Забрать', True), (rewards, 'Завершение · Выдать', False)):
        exchange_v2 |= _validate_exchange_rows(rows, items, label, take=take)
    exchange_v2 |= bool(start_take or finish_take)
    dialogs = {**draft['dialogs'], 'ready': '', 'completed': ''} if terminal else draft['dialogs']
    return canonical_definition({**draft, 'version': 2 if exchange_v2 else 1, 'objectives': objectives,
                                 'turnInNpcId': turn_in, 'dialogs': dialogs, 'rewards': {'items': rewards}})
