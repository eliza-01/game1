"""Draft-only quest authoring. Published runtime data is never written here."""
import json
import os
import re
import tempfile
from pathlib import Path
from threading import RLock
from services.quest_definitions import world_references

_ID = re.compile(r'^[a-z0-9][a-z0-9_]{0,63}$')
_MAX_DIALOG_TEXT = 4000
_ITEM_ACTION_KEYS = ('require', 'take', 'give')
AUTHORING_CAPABILITIES = {'middleDialogText': True, 'middleItemActions': True, 'emptyObjectives': True,
                          'obtainObjective': True, 'questActivation': True, 'instantRewardDialogue': True, 'multipleObtainItems': True, 'startItems': True,
                          'instantReplicaTitle': True, 'instantAuthorTitle': True, 'runtimeInstantTitle': True,
                          'questItemExchanges': True, 'terminalTalk': True, 'questCatalogArchive': True,
                          'questVersionApply': True}


def _id(value, field):
    if not isinstance(value, str) or not _ID.fullmatch(value):
        raise ValueError(f'{field}: ожидается идентификатор из латинских букв, цифр и _')
    return value


def _objective_items(value, label, min_items=1):
    if not isinstance(value, list) or not min_items <= len(value) <= 50:
        raise ValueError(f'{label}: укажите от {min_items} до 50 разных предметов.')
    rows, seen = [], set()
    for row in value:
        if (not isinstance(row, dict) or set(row) != {'itemId', 'count'}
                or type(row['itemId']) is not int or not 1 <= row['itemId'] < 2**31
                or type(row['count']) is not int or not 1 <= row['count'] < 2**31
                or row['itemId'] in seen):
            raise ValueError(f'{label}: предметы должны быть разными; количества должны быть положительными.')
        seen.add(row['itemId'])
        rows.append({'itemId': row['itemId'], 'count': row['count']})
    return rows


def _item_actions(value, index):
    # Legacy require data remains editable/round-trippable but cannot be activated.
    if not isinstance(value, dict) or set(value) - set(_ITEM_ACTION_KEYS):
        raise ValueError(f'Цель {index}: неизвестное действие с предметами')
    actions = {}
    for key in _ITEM_ACTION_KEYS:
        if key not in value:
            continue
        rows = value[key]
        if not isinstance(rows, list) or len(rows) > 50:
            raise ValueError(f'Цель {index}: допустимо до 50 предметов одного действия')
        seen, normalized = set(), []
        for row in rows:
            if (not isinstance(row, dict) or set(row) != {'itemId', 'count'}
                    or type(row['itemId']) is not int or not 1 <= row['itemId'] < 2**31
                    or type(row['count']) is not int or not 1 <= row['count'] < 2**31
                    or row['itemId'] in seen):
                raise ValueError(f'Цель {index}: некорректный или повторяющийся предмет действия')
            seen.add(row['itemId'])
            normalized.append({'itemId': row['itemId'], 'count': row['count']})
        actions[key] = normalized
    return actions


# White space used by the old JavaScript trim/replace label generator.
_LEGACY_TITLE_SPACE = re.compile(r'[\t\n\v\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+')


def instant_author_title(record):
    """Reuse truly distinct old titles, not the replica abbreviation cached by old editors."""
    explicit = record.get('authorTitle')
    if 'authorTitle' in record:
        return explicit.strip() if isinstance(explicit, str) and len(explicit.strip()) <= 160 else ''
    old = record.get('title')
    if not isinstance(old, str) or not 1 <= len(old.strip()) <= 160:
        return ''
    dialogs = record.get('dialogs')
    offer = dialogs.get('offer') if isinstance(dialogs, dict) else None
    if isinstance(offer, str):
        auto = _LEGACY_TITLE_SPACE.sub(' ', offer).strip(' ')[:80].strip() or 'Диалог с выдачей'
        if old.strip() == auto:
            return ''
    return old.strip()


def validate_draft(value):
    required = {'id', 'giverNpcId', 'objectives'}
    allowed = required | {'title', 'authorTitle', 'description', 'turnInNpcId', 'dialogs', 'rewards', 'completionMode', 'startItems', 'startTakeItems', 'finishTakeItems'}
    if not isinstance(value, dict) or not required <= set(value) or set(value) - allowed:
        raise ValueError('Некорректные поля квеста')
    if 'completionMode' in value and value['completionMode'] != 'instant':
        raise ValueError('Неизвестный тип завершения квеста.')
    instant = value.get('completionMode') == 'instant'
    ident = _id(value['id'], 'Квест')
    # New instant titles are authoring metadata, deliberately separate from the replica.
    title = value.get('title')
    if not instant and (not isinstance(title, str) or not title.strip() or len(title) > 160):
        raise ValueError('Название должно содержать от 1 до 160 символов')
    giver = _id(value['giverNpcId'], 'Выдающий NPC')
    turn_in = _id(value.get('turnInNpcId', giver), 'NPC сдачи')
    description = value.get('description', '')
    if not isinstance(description, str) or len(description) > 4000:
        raise ValueError('Описание должно быть строкой не длиннее 4000 символов')
    dialogs = value.get('dialogs', {})
    dialog_keys = ('offer', 'active', 'ready', 'completed')
    if not isinstance(dialogs, dict) or set(dialogs) - set(dialog_keys):
        raise ValueError('Некорректные состояния диалога')
    if any(not isinstance(dialogs.get(key, ''), str) or len(dialogs.get(key, '')) > _MAX_DIALOG_TEXT for key in dialog_keys):
        raise ValueError('Реплика должна быть строкой не длиннее 4000 символов')
    if 'authorTitle' in value and (not instant or not isinstance(value['authorTitle'], str)
                                   or len(value['authorTitle'].strip()) > 160):
        raise ValueError('Название диалога должно быть строкой не длиннее 160 символов.')
    author_title = instant_author_title(value) if instant else ''
    rewards = value.get('rewards', {'gold': 0, 'xp': 0, 'items': []})
    if not isinstance(rewards, dict) or set(rewards) != {'gold', 'xp', 'items'}:
        raise ValueError('Некорректные награды')
    if any(type(rewards[key]) is not int or not 0 <= rewards[key] < 2**31 for key in ('gold', 'xp')):
        raise ValueError('Золото и опыт должны быть неотрицательными целыми числами')
    if not isinstance(rewards['items'], list) or len(rewards['items']) > 50:
        raise ValueError('Некорректный список наград')
    reward_items, reward_ids = [], set()
    for row in rewards['items']:
        if (not isinstance(row, dict) or set(row) != {'itemId', 'count'}
                or type(row['itemId']) is not int or not 1 <= row['itemId'] < 2**31
                or type(row['count']) is not int or not 1 <= row['count'] < 2**31
                or row['itemId'] in reward_ids):
            raise ValueError('Некорректная или повторяющаяся награда предметом')
        reward_ids.add(row['itemId'])
        reward_items.append({'itemId': row['itemId'], 'count': row['count']})
    objectives = value['objectives']
    if not isinstance(objectives, list) or len(objectives) > 100:
        raise ValueError('Добавьте не более 100 промежуточных целей')
    ids, normalized = set(), []
    for index, row in enumerate(objectives, 1):
        if not isinstance(row, dict) or row.get('type') not in ('talk', 'kill', 'obtain', 'possess'):
            raise ValueError(f'Цель {index}: неизвестный тип')
        kind = row['type']
        if kind == 'obtain' and 'items' in row:
            if set(row) != {'id', 'type', 'items'}:
                raise ValueError(f'Шаг {index}: список предметов нельзя смешивать со старым одиночным полем.')
            step_id = _id(row['id'], f'Шаг {index}')
            if step_id in ids:
                raise ValueError(f'Шаг {index}: идентификатор повторяется')
            ids.add(step_id)
            normalized.append({'id': step_id, 'type': kind, 'items': _objective_items(row['items'], f'Шаг {index}')})
            continue
        item_objective = kind in ('obtain', 'possess')
        target_key = 'itemId' if item_objective else 'targetId'
        required_fields = {'id', 'type', 'count', target_key}
        allowed_fields = required_fields | ({'dialogText', 'itemActions', 'endsQuest'} if kind == 'talk' else set())
        if not required_fields <= set(row) or set(row) - allowed_fields:
            raise ValueError(f'Цель {index}: некорректные поля')
        ident_row = _id(row['id'], f'Цель {index}')
        if ident_row in ids:
            raise ValueError(f'Цель {index}: идентификатор повторяется')
        ids.add(ident_row)
        count = row['count']
        if type(count) is not int or not 1 <= count < 2**31:
            raise ValueError(f'Цель {index}: количество должно быть положительным целым')
        target = row[target_key]
        if item_objective:
            if type(target) is not int or not 1 <= target < 2**31:
                raise ValueError(f'Цель {index}: некорректный ID предмета')
        else:
            _id(target, f'Цель {index}: цель')
        objective = {'id': ident_row, 'type': kind, 'count': count, target_key: target}
        if 'dialogText' in row:
            line = row['dialogText']
            if not isinstance(line, str) or len(line) > _MAX_DIALOG_TEXT:
                raise ValueError(f'Цель {index}: реплика должна быть строкой не длиннее {_MAX_DIALOG_TEXT} символов')
            objective['dialogText'] = line
        if 'itemActions' in row:
            objective['itemActions'] = _item_actions(row['itemActions'], index)
        if 'endsQuest' in row:
            if row['endsQuest'] is not True or index != len(objectives):
                raise ValueError(f'Этап {index}: завершать квест может только последний диалог.')
            objective['endsQuest'] = True
        normalized.append(objective)
    start_take = _objective_items(value.get('startTakeItems', []), 'Забрать при принятии', min_items=0)
    finish_take = _objective_items(value.get('finishTakeItems', []), 'Забрать в финале', min_items=0)
    start_items = _objective_items(value.get('startItems', []), 'Выдача при принятии', min_items=0)
    if instant and (start_items or start_take or normalized or giver != turn_in or description.strip()
                    or any(dialogs.get(key, '').strip() for key in ('active', 'ready', 'completed'))
                    or rewards['gold'] or rewards['xp']):
        raise ValueError('Диалог с выдачей: один NPC, одна реплика и предметы, без целей, других реплик и числовых наград.')
    return {**({'completionMode': 'instant'} if instant else {}),
            **({'startItems': start_items} if start_items else {}),
            **({'startTakeItems': start_take} if start_take else {}),
            **({'finishTakeItems': finish_take} if finish_take else {}),
            **({'title': title.strip()} if not instant else {}),
            **({'authorTitle': author_title} if author_title else {}),
            'id': ident, 'description': description,
            'giverNpcId': giver, 'turnInNpcId': turn_in, 'objectives': normalized,
            'dialogs': {key: dialogs.get(key, '') for key in dialog_keys},
            'rewards': {'gold': rewards['gold'], 'xp': rewards['xp'], 'items': reward_items}}


class QuestDrafts:
    def __init__(self, root):
        self.root = Path(root)
        self.path = self.root / 'assets' / 'authoring' / 'quest-drafts.json'
        self.lock = RLock()

    def references(self):
        def load(name):
            return json.loads((self.root / 'assets' / 'manifests' / name).read_text(encoding='utf-8'))
        items = load('items.json')['items']
        return {**world_references(self.root),
            'items': [{'id': row['id'], 'name': row.get('name') or row.get('slug') or str(row['id'])}
                      for row in items if isinstance(row, dict) and type(row.get('id')) is int and not row.get('retired')],
        }

    def read(self):
        with self.lock:
            if not self.path.exists():
                return {'revision': 0, 'drafts': []}
            data = json.loads(self.path.read_text(encoding='utf-8'))
            if (not isinstance(data, dict) or set(data) != {'revision', 'drafts'}
                    or type(data['revision']) is not int or data['revision'] < 0
                    or not isinstance(data['drafts'], list)):
                raise ValueError('Файл черновиков повреждён')
            drafts = [validate_draft(row) for row in data['drafts']]
            if len({row['id'] for row in drafts}) != len(drafts):
                raise ValueError('Повторяющийся идентификатор черновика')
            return {'revision': data['revision'], 'drafts': drafts}

    def save(self, payload):
        if not isinstance(payload, dict) or set(payload) != {'revision', 'draft', 'originalId'}:
            raise ValueError('Некорректный запрос сохранения')
        draft = validate_draft(payload['draft'])
        original = payload['originalId']
        if original is not None:
            _id(original, 'Исходный квест')
            if draft['id'] != original:
                raise ValueError('Идентификатор существующего квеста нельзя изменять')
        with self.lock:
            refs = self.references()
            npc_ids = {row['id'] for row in refs['npcs']}
            monster_ids = {row['id'] for row in refs['monsters']}
            item_ids = {row['id'] for row in refs['items']}
            terminal = draft['objectives'] and draft['objectives'][-1].get('endsQuest')
            if draft['giverNpcId'] not in npc_ids or (not terminal and draft['turnInNpcId'] not in npc_ids):
                raise ValueError('Выдающий NPC или NPC сдачи не найден в реестре')
            if any(row['itemId'] not in item_ids for row in draft.get('startItems', [])):
                raise ValueError('Предмет для выдачи при принятии не найден в реестре.')
            for field, caption in (('startTakeItems', 'Забрать при принятии'), ('finishTakeItems', 'Забрать в финале')):
                if any(row['itemId'] not in item_ids for row in draft.get(field, [])):
                    raise ValueError(f'{caption}: предмет не найден в Items.')
            if any(row['itemId'] not in item_ids for row in draft['rewards']['items']):
                raise ValueError('Предмет награды не найден в реестре')
            for index, row in enumerate(draft['objectives'], 1):
                if row['type'] == 'obtain' and 'items' in row:
                    if any(item['itemId'] not in item_ids for item in row['items']):
                        raise ValueError(f'Шаг {index}: один из предметов не найден в реестре.')
                    continue
                valid = (row['itemId'] in item_ids if row['type'] in ('obtain', 'possess') else
                         row['targetId'] in (npc_ids if row['type'] == 'talk' else monster_ids))
                if not valid:
                    raise ValueError(f'Цель {index}: выбранный объект не найден в реестре')
                actions = row.get('itemActions', {})
                if any(entry['itemId'] not in item_ids for entries in actions.values() for entry in entries):
                    raise ValueError(f'Цель {index}: предмет действия не найден в реестре')
            data = self.read()
            if type(payload['revision']) is not int or payload['revision'] != data['revision']:
                raise ValueError('Черновики изменились. Скопируйте свои правки, обновите список и откройте черновик заново.')
            existing = next((i for i, row in enumerate(data['drafts']) if row['id'] == draft['id']), None)
            if original is None and existing is not None:
                raise ValueError('Черновик с таким идентификатором уже существует')
            if original is not None and existing is None:
                raise ValueError('Черновик больше не существует')
            stored = data['drafts'][existing] if existing is not None else None
            if (draft.get('completionMode') == 'instant' and not draft.get('authorTitle')
                    and (not stored or stored.get('completionMode') != 'instant' or stored.get('authorTitle'))):
                raise ValueError('Укажите отдельное название диалога в редакторе.')
            if existing is None:
                data['drafts'].append(draft)
            else:
                data['drafts'][existing] = draft
            data['revision'] += 1
            self._write(data)
            return data

    def delete(self, payload):
        if not isinstance(payload, dict) or set(payload) != {'revision', 'id'}:
            raise ValueError('Некорректный запрос удаления')
        ident = _id(payload['id'], 'Квест')
        with self.lock:
            data = self.read()
            if type(payload['revision']) is not int or payload['revision'] != data['revision']:
                raise ValueError('Черновики изменились. Обновите список перед удалением.')
            retained = [row for row in data['drafts'] if row['id'] != ident]
            if len(retained) == len(data['drafts']):
                raise ValueError('Черновик больше не существует')
            data['drafts'] = retained
            data['revision'] += 1
            self._write(data)
            return data

    def _write(self, data):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', newline='\n',
                                             dir=self.path.parent, delete=False) as handle:
                temporary = handle.name
                json.dump(data, handle, ensure_ascii=False, indent=2)
                handle.write('\n')
            os.replace(temporary, self.path)
        finally:
            if temporary and os.path.exists(temporary):
                os.unlink(temporary)
