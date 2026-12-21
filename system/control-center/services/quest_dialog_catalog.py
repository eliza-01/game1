"""Authoring access to the same role catalog mounted by Rojo."""
import json
import math
import os
import re
from pathlib import Path
import tempfile
from threading import RLock
from localization.catalog import read_catalog
from services.mnpc_capture_bridge import request_studio
from services.item_catalog import ICON_GROUPS, ICON_KEYS, ItemCatalog
from services.npc_shop_publication import publication_view
from services.quest_drafts import QuestDrafts, instant_author_title, validate_draft
from services import quest_definitions, quest_revision_updates, npc_roles


SHOP_ICON_GROUPS = {**ICON_GROUPS, 'Shops': ('WeaponShop','Forge','Woodworking','SickleAndHammer')}
SHOP_ICON_KEYS = frozenset(ICON_KEYS) | frozenset(SHOP_ICON_GROUPS['Shops'])


class QuestDialogCatalog:
    def __init__(self, root: Path, localization=None, *, role_localization=None, npc_spawns=None):
        self.root = root
        self.path = root / 'assets/manifests/quest-dialogs.model.json'
        self.lock = RLock()
        self.localization = localization or (lambda: read_catalog(root))
        self.drafts = QuestDrafts(root)
        self.role_localization = role_localization
        self.npc_spawns = npc_spawns

    def read(self):
        with self.lock:
            model = json.loads(self.path.read_text(encoding='utf-8'))
            data = json.loads(model['properties']['Value'])
            if model['className'] != 'StringValue' or data['schemaVersion'] != 2:
                raise ValueError('Unsupported quest catalog')
            return data

    def snapshot(self):
        with self.lock:
            return self._snapshot_locked()

    def _snapshot_locked(self):
        data = self.read()
        shops = data.get('shops') or {}
        capabilities, shop_views = set(), {key: {'shopId': key, 'roles': []} for key in shops}
        for role_id, role in data.get('roles', {}).items():
            dialog = data.get('dialogs', {}).get(role.get('dialog'), {})
            bound = set()
            for action in dialog.get('actions', role.get('actions', [])):
                if not isinstance(action, dict) or not isinstance(action.get('type'), str):
                    continue
                capabilities.add(action['type'])
                shop_id = action.get('shopId')
                if action['type'] == 'open_shop' and isinstance(shop_id, str) and shop_id in shop_views and shop_id not in bound:
                    bound.add(shop_id)
                    shop_views[shop_id]['roles'].append(role_id)
        placed = npc_roles.read_placements(self.root)
        behavior = npc_roles.legacy_behaviors(data, placed)
        try:
            items = ItemCatalog(self.root).load()
        except (OSError, ValueError, KeyError, TypeError):
            # A missing or unreadable item projection must not break draft, role or route editing.
            publication = {'available': False, 'items': [], 'retiredSlugs': [], 'bindingIssues': [], 'shops': {}}
        else:
            publication = publication_view(data, items, reachable_roles=set(behavior.values()) if placed is not None else None)
        groups = self.localization()['groups']
        identities, actor_keys = self._identity_preview(data)
        role_placements, effective = npc_roles.placement_views(data, placed, behavior)
        role_keys = {role.get(field) for role in data.get('roles', {}).values() for field in ('nameKey', 'titleKey')}
        texts = {**groups.get('quests', {}), **{key: groups['actors'][key] for key in actor_keys | role_keys |
                                              {row['assetNameKey'] for row in role_placements}
                                              if key in groups.get('actors', {})}}
        legacy_labels = {}
        for ident, definition in data.get('questDefinitions', {}).items():
            if isinstance(definition, dict) and definition.get('completionMode') == 'instant':
                label = instant_author_title(definition)
                if label:
                    legacy_labels[ident] = label
        return {**data, 'texts': texts, 'npcIdentityPreview': identities, 'instantLegacyAuthorTitles': legacy_labels,
                'capabilities': sorted(capabilities), 'shops': shops, 'shopBindings': shop_views,
                'shopPublication': publication, 'shopIconGroups': SHOP_ICON_GROUPS,
                'roleEditor': self.role_localization is not None and self.npc_spawns is not None,
                'rolePlacements': role_placements, 'presentationByDefinition': effective}

    def save_role(self, payload):
        if self.role_localization is None:
            raise RuntimeError('Редактор ролей недоступен: нужен общий каталог локализации.')
        with self.lock:
            data = self.read()
            role_id, labels, role = npc_roles.prepare_edit(data, payload)
            old = self.path.read_bytes()
            written = None
            try:
                with self.role_localization.edit_role_labels(labels) as changed:
                    roles = data.setdefault('roles', {})
                    if changed or roles.get(role_id) != role:
                        roles[role_id] = role
                        data['revision'] += 1
                        self._persist(data)
                        written = self.path.read_bytes()
            except Exception:
                if written is not None and self.path.read_bytes() == written:
                    from services.projection_io import atomic_text
                    atomic_text(self.path, old.decode('utf-8'), newline='')
                raise
            return {**self.snapshot(), 'savedRoleId': role_id}

    def assign_role(self, payload):
        if self.npc_spawns is None:
            raise RuntimeError('Назначение ролей недоступно.')
        with self.lock:
            data = self.read()
            role_id, spawn_id, revision = npc_roles.prepare_assignment(data, payload)
            self.npc_spawns.set_npc_role(spawn_id, revision, role_id)
            return self.snapshot()

    def _identity_preview(self, data):
        try:
            manifest = json.loads((self.root / 'assets/manifests/npc-spawns.json').read_text(encoding='utf-8'))
            definitions = manifest.get('npcDefinitions') or {}
        except (OSError, ValueError):
            return {}, set()
        identities, keys = {}, set()
        for ident in data.get('assignments', {}):
            row = definitions.get(ident, {})
            slug = row.get('assetSlug')
            if isinstance(slug, str) and slug:
                key = 'actors.' + slug
                keys.add(key)
                identities[ident] = {'assetSlug': slug, 'assetNameKey': key, 'nameOverride': row.get('name') or '',
                                     'titleOverride': row.get('title') or ''}
        return identities, keys

    @staticmethod
    def _positive_count(value, field):
        if type(value) is not int or value < 1 or value > 1_000_000:
            raise ValueError(f'{field} must be an integer from 1 to 1000000')
        return value

    @staticmethod
    def _item_ref(value, field):
        if not isinstance(value, str) or not value or len(value) > 80:
            raise ValueError(f'{field} must be a non-empty item slug')
        return value

    @staticmethod
    def _shop_id(value):
        if not isinstance(value, str) or not re.fullmatch(r'[a-z0-9][a-z0-9_-]{0,63}', value):
            raise ValueError('shop id must contain lowercase latin letters, numbers, _ or -')
        return value

    def _persist(self, data):
        model = {'className': 'StringValue', 'properties': {
            'Value': json.dumps(data, ensure_ascii=False, separators=(',', ':'), allow_nan=False)
        }}
        with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', newline='\n',
                                         dir=self.path.parent, delete=False) as handle:
            temporary = Path(handle.name)
            try:
                json.dump(model, handle, ensure_ascii=False, indent=2)
                handle.write('\n'); handle.close(); os.replace(temporary, self.path)
            finally:
                handle.close(); temporary.unlink(missing_ok=True)

    @staticmethod
    def _presentation_title(data, ident):
        entries = data.get('questPresentation')
        row = entries.get(ident) if isinstance(entries, dict) else None
        title = row.get('title') if isinstance(row, dict) else None
        return title if isinstance(title, str) and 1 <= len(title.strip()) <= 160 else None

    @staticmethod
    def _write_presentation(data, ident, row):
        entries = data.setdefault('questPresentation', {})
        if not isinstance(entries, dict):
            raise ValueError('Некорректный каталог названий. Игровые данные не изменены.')
        entries[ident] = row

    def _presented_drafts(self, drafts, data):
        rows = []
        for draft in drafts['drafts']:
            title = self._presentation_title(data, draft['id']) if draft.get('completionMode') == 'instant' else None
            rows.append({**draft, 'authorTitle': title} if title else draft)
        return {**drafts, 'drafts': rows, 'catalogRevision': data['revision'],
                'questApplyStatus': quest_revision_updates.describe_drafts(self.root, rows, data)}

    def authoring_drafts(self):
        with self.lock, self.drafts.lock:
            return self._presented_drafts(self.drafts.read(), self.read())

    def save_quest_draft(self, payload):
        """For an active instant quest, a title-only save commits one runtime model."""
        if set(payload) != {'revision', 'originalId', 'draft', 'catalogRevision'}:
            raise ValueError('Некорректный запрос сохранения квеста')
        request = {key: value for key, value in payload.items() if key != 'catalogRevision'}
        draft = validate_draft(payload['draft'])
        with self.lock, self.drafts.lock:
            data = self.read()
            drafts = self.drafts.read()
            previous = next((row for row in drafts['drafts'] if row['id'] == draft['id']), None)
            active = data.get('questDefinitions', {}).get(draft['id'])
            if not (active and active.get('completionMode') == 'instant' and previous
                    and previous.get('completionMode') == 'instant' and draft.get('completionMode') == 'instant'
                    and payload['originalId'] == draft['id']):
                return self._presented_drafts(self.drafts.save(request), data)
            if type(payload['revision']) is not int or payload['revision'] != drafts['revision']:
                raise ValueError('Черновики изменились. Обновите список перед сохранением.')
            same_body = quest_definitions.canonical_definition(draft) == quest_definitions.canonical_definition(previous)
            old_title = self._presentation_title(data, draft['id'])
            want = draft.get('authorTitle')
            shown_title = old_title or previous.get('authorTitle')
            if not same_body:
                if want != shown_title:
                    raise ValueError('Название в игре меняется отдельно. Сохраните только название или только изменения черновика.')
                return self._presented_drafts(self.drafts.save(request), data)
            if want == old_title:
                return self._presented_drafts(drafts, data)
            if type(payload['catalogRevision']) is not int or payload['catalogRevision'] != data['revision']:
                raise ValueError('Игровой каталог изменился. Обновите страницу перед переименованием.')
            row = quest_definitions.present_instant_title(want, active)
            self._write_presentation(data, draft['id'], row)
            data['revision'] += 1
            self._persist(data)
            return {**self._presented_drafts(drafts, data), 'updatedPresentation': {'id': draft['id'], **row}}

    def activate_quest(self, payload):
        if (not isinstance(payload, dict) or set(payload) not in ({'revision', 'id'}, {'revision', 'id', 'catalogRevision'})
                or type(payload['revision']) is not int or not isinstance(payload['id'], str)):
            raise ValueError('Некорректный запрос активации квеста')
        with self.lock, self.drafts.lock:
            drafts = self.drafts.read()
            if payload['revision'] != drafts['revision']:
                raise ValueError('Черновики изменились. Обновите список перед активацией.')
            draft = next((row for row in drafts['drafts'] if row['id'] == payload['id']), None)
            if draft is None:
                raise ValueError('Сохранённый черновик не найден')
            data = self.read()
            if 'catalogRevision' in payload:
                self._quest_catalog_revision(data, payload['catalogRevision'])
            if draft['id'] in data.get('quests', {}):
                raise ValueError('Этот ID уже занят существующим квестом')
            if draft['id'] in data.get('inactiveQuestDefinitions', {}):
                raise ValueError('Этот ID сохранён в архиве. Верните точную игровую версию из архива или возьмите другой ID.')
            quest_definitions.validate_quest_mode(self.root)
            definition = quest_definitions.compile_definition(draft, self.drafts.references(), ItemCatalog(self.root).load())
            active = data.setdefault('questDefinitions', {})
            previous = active.get(draft['id'])
            if previous is not None and quest_definitions.canonical_definition(previous) != definition:
                raise ValueError('Активная версия неизменяема. Для другого сценария создайте черновик с новым ID.')
            if previous is None:
                if definition.get('completionMode') == 'instant' and draft.get('authorTitle'):
                    self._write_presentation(data, draft['id'], quest_definitions.present_instant_title(
                        draft['authorTitle'], definition))
                active[draft['id']] = definition
                data['revision'] += 1
                self._persist(data)
            title = self._presentation_title(data, draft['id'])
            return {'revision': data['revision'], 'definition': definition,
                    'presentation': {'title': title} if title else None}

    @staticmethod
    def _quest_catalog_revision(data, expected):
        if type(expected) is not int or expected != data['revision']:
            raise ValueError('Игровой каталог изменился. Нажмите «Обновить» перед повтором.')

    @staticmethod
    def _active_quest(data, ident):
        active = data.get('questDefinitions', {})
        row = active.get(ident)
        if (not isinstance(row, dict) or row.get('id') != ident or ident in data.get('quests', {})
                or ident in data.get('inactiveQuestDefinitions', {})):
            raise ValueError('Этого квеста нет среди активных авторских квестов. Обновите каталог.')
        return row

    @staticmethod
    def _replace_quest(data, ident, definition, presentation, previous):
        titles = data.setdefault('questPresentation', {})
        if presentation is None:
            titles.pop(ident, None)
        else:
            titles[ident] = presentation
        data['questDefinitions'][ident] = definition
        data.setdefault('questPreviousVersions', {})[ident] = previous
        data['revision'] += 1

    def _quest_update_result(self, data, drafts, ident, *, changed):
        return {'id': ident, 'revision': data['revision'], 'changed': changed,
                'definition': data['questDefinitions'][ident],
                'presentation': data.get('questPresentation', {}).get(ident),
                'previous': data.get('questPreviousVersions', {}).get(ident),
                'drafts': self._presented_drafts(drafts, data)}

    def apply_quest_draft(self, payload):
        if (not isinstance(payload, dict) or set(payload) != {'id', 'revision', 'catalogRevision'}
                or not isinstance(payload['id'], str) or type(payload['revision']) is not int
                or type(payload['catalogRevision']) is not int):
            raise ValueError('Некорректный запрос применения черновика.')
        ident, expected = payload['id'], payload['catalogRevision']
        with self.lock, self.drafts.lock:
            data, drafts = self.read(), self.drafts.read()
            if payload['revision'] != drafts['revision']:
                raise ValueError('Черновики изменились. Обновите список перед применением.')
            draft = next((row for row in drafts['drafts'] if row['id'] == ident), None)
            old = self._active_quest(data, ident)
            if draft is None:
                raise ValueError('Нет сохранённого черновика этого квеста.')
            previous = data.get('questPreviousVersions', {}).get(ident, {})
            is_retry = (data['revision'] == expected + 1 and previous.get('appliedFrom') ==
                        {'catalogRevision': expected, 'draftRevision': drafts['revision']})
            if not is_retry:
                self._quest_catalog_revision(data, expected)
            refs, items = quest_revision_updates.context(self.root)
            title = data.get('questPresentation', {}).get(ident)
            candidate, next_title = quest_revision_updates.compile_replacement(draft, old, title, refs, items)
            if quest_revision_updates.equivalent(old, title, candidate, next_title):
                return self._quest_update_result(data, drafts, ident, changed=False)
            if is_retry:
                self._quest_catalog_revision(data, expected)
            record = {'definition': old, 'appliedFrom': {'catalogRevision': expected, 'draftRevision': drafts['revision']}}
            if title is not None:
                record['presentation'] = title
            self._replace_quest(data, ident, candidate, next_title, record)
            self._persist(data)
            return self._quest_update_result(data, drafts, ident, changed=True)

    def restore_previous_quest(self, payload):
        if (not isinstance(payload, dict) or set(payload) != {'id', 'catalogRevision'}
                or not isinstance(payload['id'], str) or type(payload['catalogRevision']) is not int):
            raise ValueError('Некорректный запрос возврата предыдущей версии.')
        ident, expected = payload['id'], payload['catalogRevision']
        with self.lock, self.drafts.lock:
            data, drafts = self.read(), self.drafts.read()
            self._quest_catalog_revision(data, expected)
            active = self._active_quest(data, ident)
            previous = data.get('questPreviousVersions', {}).get(ident)
            if (not isinstance(previous, dict) or not isinstance(previous.get('definition'), dict)
                    or previous['definition'].get('id') != ident):
                raise ValueError('Нет сохранённой предыдущей версии этого квеста.')
            definition = previous['definition']
            refs, items = quest_revision_updates.context(self.root)
            quest_revision_updates.validate_recovery(definition, self.root, refs, items)
            title = data.get('questPresentation', {}).get(ident)
            record = {'definition': active}
            if title is not None:
                record['presentation'] = title
            self._replace_quest(data, ident, definition, previous.get('presentation'), record)
            self._persist(data)
            return self._quest_update_result(data, drafts, ident, changed=True)

    def set_quest_available(self, payload, *, available):
        if (not isinstance(payload, dict) or set(payload) != {'catalogRevision', 'id'}
                or not isinstance(payload['id'], str) or not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', payload['id'])):
            raise ValueError('Некорректный запрос изменения игрового каталога.')
        ident = payload['id']
        with self.lock:
            data = self.read()
            self._quest_catalog_revision(data, payload['catalogRevision'])
            if ident in data.get('quests', {}):
                raise ValueError('Старые сюжетные маршруты нельзя менять из каталога авторских квестов.')
            active = data.setdefault('questDefinitions', {})
            archive = data.setdefault('inactiveQuestDefinitions', {})
            titles = data.get('questPresentation', {})
            if any(not isinstance(mapping, dict) for mapping in (active, archive, titles)):
                raise ValueError('Некорректный каталог квестов. Изменения не сохранены.')
            if available:
                record = archive.get(ident)
                if (ident in active or not isinstance(record, dict) or not isinstance(record.get('definition'), dict)
                        or record['definition'].get('id') != ident or ident in titles):
                    raise ValueError('Эта версия недоступна для возврата. Обновите список.')
                definition = record['definition']
                refs, items = quest_revision_updates.context(self.root)
                quest_revision_updates.validate_recovery(definition, self.root, refs, items)
                active[ident] = definition
                if 'presentation' in record:
                    self._write_presentation(data, ident, record['presentation'])
                del archive[ident]
                if not archive:
                    del data['inactiveQuestDefinitions']
            else:
                definition = active.get(ident)
                if not isinstance(definition, dict) or definition.get('id') != ident or ident in archive:
                    raise ValueError('Этот авторский квест больше не в игровом каталоге. Обновите список.')
                record = {'definition': active.pop(ident)}
                if ident in titles:
                    record['presentation'] = titles.pop(ident)
                archive[ident] = record
            data['revision'] += 1
            self._persist(data)
            return {'revision': data['revision'], 'questDefinitions': active,
                    'questPresentation': data.get('questPresentation', {}),
                    'inactiveQuestDefinitions': archive,
                    'drafts': self._presented_drafts(self.drafts.read(), data)}

    def save_shop(self, payload):
        with self.lock:
            data = self.read()
            data.setdefault('shops', {})
            if payload.get('revision') != data['revision']:
                raise ValueError('Catalog changed. Reload before saving.')
            shop = payload.get('shop')
            if not isinstance(shop, dict):
                raise ValueError('Shop object is required')
            shop_id = self._shop_id(shop.get('id'))
            title = self._item_ref(shop.get('title'), 'shop title')
            if not title.strip():
                raise ValueError('Shop title must not be blank')
            previous = data['shops'].get(shop_id, {})
            shop_icon = shop.get('iconKey', previous.get('iconKey',''))
            if shop_icon not in SHOP_ICON_KEYS:
                raise ValueError('Shop icon is not registered')
            old_pages = {page['id']:page for page in previous.get('pages', [])}
            pages = shop.get('pages')
            if not isinstance(pages, list) or not pages:
                raise ValueError('Shop must contain at least one page')
            page_ids, normalized_pages = set(), []
            for page_index, page in enumerate(pages, 1):
                if not isinstance(page, dict):
                    raise ValueError(f'page {page_index} is invalid')
                page_id = self._item_ref(page.get('id'), f'page {page_index} id')
                if page_id in page_ids:
                    raise ValueError(f'Duplicate page id: {page_id}')
                page_ids.add(page_id)
                page_title = self._item_ref(page.get('title'), f'page {page_index} title')
                page_icon = page.get('iconKey', '')
                if page_icon not in SHOP_ICON_KEYS:
                    raise ValueError(f'page {page_index} icon is not registered')
                recipes = page.get('recipes')
                if not isinstance(recipes, list) or len(recipes) > 20:
                    raise ValueError(f'page {page_index} must contain 0..20 recipes')
                recipe_ids, normalized_recipes = set(), []
                old_recipes = {r['id']:r for r in old_pages.get(page_id, {}).get('recipes', [])}
                for recipe_index, recipe in enumerate(recipes, 1):
                    if not isinstance(recipe, dict):
                        raise ValueError(f'recipe {recipe_index} is invalid')
                    recipe_id = self._item_ref(recipe.get('id'), f'recipe {recipe_index} id')
                    if recipe_id in recipe_ids:
                        raise ValueError(f'Duplicate recipe id in {page_id}: {recipe_id}')
                    recipe_ids.add(recipe_id)
                    product = recipe.get('product')
                    ingredients = recipe.get('ingredients')
                    if not isinstance(product, dict) or not isinstance(ingredients, list) or not ingredients:
                        raise ValueError(f'recipe {recipe_id} requires product and ingredients')
                    product = {'slug': self._item_ref(product.get('slug'), f'{recipe_id} product'),
                               'count': self._positive_count(product.get('count'), f'{recipe_id} product count')}
                    normalized_ingredients = []
                    for ingredient_index, ingredient in enumerate(ingredients, 1):
                        if not isinstance(ingredient, dict):
                            raise ValueError(f'{recipe_id} ingredient {ingredient_index} is invalid')
                        normalized_ingredients.append({
                            'slug': self._item_ref(ingredient.get('slug'), f'{recipe_id} ingredient'),
                            'count': self._positive_count(ingredient.get('count'), f'{recipe_id} ingredient count'),
                        })
                    extras = {key: value for key, value in old_recipes.get(recipe_id, {}).items()
                              if key in {'title', 'titleKey', 'stock'}}
                    normalized_recipes.append({**extras, 'id': recipe_id, 'product': product,
                                               'ingredients': normalized_ingredients})
                normalized_pages.append({'id': page_id, 'title': page_title, 'iconKey': page_icon, 'recipes': normalized_recipes})
            updated = {'id': shop_id, 'title': title, 'pages': normalized_pages}
            if shop_icon:
                updated['iconKey'] = shop_icon
            if data['shops'].get(shop_id) == updated:
                return self.snapshot()
            data['shops'][shop_id] = updated
            data['revision'] += 1
            self._persist(data)
            return self.snapshot()

    def save_bindings(self, payload):
        with self.lock:
            data = self.read()
            if payload.get('revision') != data['revision']:
                raise ValueError('Catalog changed. Reload before saving.')
            bindings = payload.get('bindings')
            if not isinstance(bindings, list):
                raise ValueError('Bindings must be a list')
            shop_ids = set(data.get('shops', {}))
            requested = {}
            for binding in bindings:
                role_id = binding.get('roleId') if isinstance(binding, dict) else None
                shop_id = binding.get('shopId') if isinstance(binding, dict) else None
                if role_id not in data.get('roles', {}):
                    raise ValueError('Binding role does not exist')
                if shop_id not in shop_ids and shop_id not in (None, ''):
                    raise ValueError('Binding shop does not exist')
                if role_id in requested:
                    raise ValueError('Duplicate role binding')
                requested[role_id] = shop_id or None
            # A dialog can be shared: reject divergent edits before writing rather than letting the last role win.
            proposals, unchanged = {}, set()
            for role_id, role in data['roles'].items():
                dialog_id = role.get('dialog')
                dialog = data.get('dialogs', {}).get(dialog_id)
                if dialog is None:
                    if role_id in requested:
                        raise ValueError(f'Role {role_id} references missing dialog: {dialog_id}')
                    continue
                previous = dialog.get('actions', role.get('actions', []))
                shops = [action.get('shopId') for action in previous
                         if isinstance(action, dict) and action.get('type') == 'open_shop']
                shop_id = requested.get(role_id)
                if role_id not in requested or shops == ([shop_id] if shop_id else []):
                    unchanged.add(dialog_id)
                    continue
                actions = [action for action in previous
                           if not (isinstance(action, dict) and action.get('type') == 'open_shop')]
                if shop_id:
                    actions.append({'type': 'open_shop', 'shopId': shop_id})
                if dialog_id in proposals and proposals[dialog_id] != actions:
                    raise ValueError('Cannot assign different shops to roles sharing a dialog')
                proposals[dialog_id] = actions
            if unchanged.intersection(proposals):
                raise ValueError('Cannot change a shared dialog for only one role')
            if not proposals:
                return self.snapshot()
            for dialog_id, actions in proposals.items():
                data['dialogs'][dialog_id]['actions'] = actions
            data['revision'] += 1
            self._persist(data)
            return self.snapshot()

    def save_destination(self, payload):
        return self._save(payload, 'destination', self._point(payload['destination'], optional=True))

    @staticmethod
    def _point(point, *, optional=False):
        if optional and point == []:
            return point
        if not isinstance(point, list) or len(point) != 3 or any(
            type(value) not in (int, float) or not math.isfinite(value) or abs(value) > 100_000
            for value in point
        ):
            raise ValueError('Enter three valid world coordinates.')
        return point

    def open_route(self, quest_id):
        data = self.read()
        quest = data['quests'][quest_id]
        result = request_studio(
            {'quest': quest_id, 'revision': data['revision'], 'points': (quest.get('route') or {}).get('points', [])},
            command_name='quest-route-open', result_path='/quest-route-open-result',
            identity_keys=('quest', 'revision'), result_key='opened', timeout_seconds=12)
        if result is not True:
            raise ValueError('Studio did not open the quest route editor')
        return {'opened': True}

    def save_route(self, payload):
        points, path = payload['points'], payload['path']
        if points == [] and path == []:
            return self._save(payload, 'route', None)
        for values, limit in ((points, 96), (path, 672)):
            if not isinstance(values, list) or not 2 <= len(values) <= limit:
                raise ValueError('Invalid quest route point count')
            for point in values:
                self._point(point)
            if any(math.dist(a, b) < 0.001 for a, b in zip(values, values[1:])):
                raise ValueError('Adjacent route points must be distinct')
        if any(math.dist(a, b) > 1 for a, b in ((points[0], path[0]), (points[-1], path[-1]))):
            raise ValueError('Baked route endpoints do not match the authored points')
        return self._save(payload, 'route', {'points': points, 'path': path})

    def _save(self, payload, field, value):
        with self.lock:
            data = self.read()
            if payload['revision'] != data['revision']:
                raise ValueError('Catalog changed. Reload before saving.')
            quest = data['quests'][payload['quest']]
            if quest.get(field) == value:
                return self.snapshot()
            if value is None:
                quest.pop(field, None)
            else:
                quest[field] = value
            data['revision'] += 1
            self._persist(data)
            return self.snapshot()
