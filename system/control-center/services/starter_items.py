"""Authoring validation for the initial session bag, using its runtime catalog."""
from __future__ import annotations

import json

from .item_catalog import ItemCatalog, EQUIPMENT_KINDS, MAX_ID, integer
from .tool_profiles import load as tool_profiles

# The editor owns no capacity setting. Runtime also enforces DevInventoryConfig's
# exact InventorySlots in its real staged transaction.
BAG_SLOTS = 30


def normalize_starter_items(data):
    """Check stored shape even if an external item was later removed."""
    if not isinstance(data, list) or len(data) > BAG_SLOTS:
        raise ValueError(f'Стартовый набор: список до {BAG_SLOTS} строк')
    result, seen, equipped = [], set(), False
    for row in data:
        if not isinstance(row, dict) or set(row) not in ({'itemId', 'quantity'}, {'itemId', 'quantity', 'equip'}):
            raise ValueError('Стартовый набор: укажите предмет и количество')
        item_id = integer(row['itemId'], 'itemId', 1, MAX_ID)
        qty = integer(row['quantity'], 'quantity', 1, MAX_ID)
        equip = row.get('equip', False)
        if type(equip) is not bool:
            raise ValueError('Стартовый набор: equip должен быть логическим значением')
        if item_id in seen:
            raise ValueError(f'Предмет #{item_id} уже добавлен')
        if equip and equipped:
            raise ValueError('Экипировать при входе можно только один предмет')
        result.append(dict(itemId=item_id, quantity=qty, **({'equip': True} if equip else {})))
        seen.add(item_id)
        equipped = equipped or equip
    return result


def _rows(root, relative, key):
    try:
        payload = json.loads((root / relative).read_text(encoding='utf-8'))
        rows = payload[key]
        return rows if isinstance(rows, list) else []
    except (OSError, ValueError, KeyError, TypeError):
        return []


def authoring_view(root):
    # This is the same exported view the running game consumes. It contains
    # registered equipment without visuals and materials even without icons.
    try:
        items = ItemCatalog(root).load()['items']
    except (OSError, ValueError):
        return {'items': [], 'slots': BAG_SLOTS, 'available': False}
    models = {r['slug'] for r in _rows(root, 'assets/manifests/weapons.json', 'items')
              if isinstance(r, dict) and isinstance(r.get('slug'), str) and r.get('status') == 'PUBLISHED'
              and str(r.get('model_asset_id', '')).isdigit()
              and str(r.get('server_storage_path', '')).startswith('ServerStorage.')}
    profiles = {r['id'] for r in _rows(root, 'config/balance/gameplay.json', 'weapons')
                if isinstance(r, dict) and isinstance(r.get('id'), str)}
    noncombat_profiles = tool_profiles(root)
    try:
        import json
        armor_sets=json.loads((root/"assets/manifests/armor-equipment.json").read_text(encoding="utf8"))["sets"]
    except (OSError,ValueError,KeyError): armor_sets={}
    armor_profiles={r["id"] for r in _rows(root,"config/balance/gameplay.json","armor")}
    rows = []
    for row in items:
        if row.get('retired') or row['kind'] == 'currency' and row['subtype'] != 'stack':
            continue
        rows.append(dict(itemId=row['id'], name=row['name'], iconKey=row['iconKey'],
                         maxStack=row['maxStack'],
                         canEquip=(row['kind']=='armor' and bool(armor_sets.get(row['modelSlug'],{}).get('archetypes')) and row['balanceId'] in armor_profiles) or (row['kind'] in ('weapon','tool') and row['modelSlug'] in models
                         and (row['balanceId'] in profiles or (row['kind'] == 'tool' and row['balanceId'] in noncombat_profiles)))))
    return {'items': rows, 'slots': BAG_SLOTS, 'available': True}


def checked_save(root, data):
    rows = normalize_starter_items(data)
    if not rows:
        return rows
    view = authoring_view(root)
    if not view['available']:
        raise ValueError('Игровой каталог предметов недоступен')
    choices = {row['itemId']: row for row in view['items']}
    used = 0
    for row in rows:
        item = choices.get(row['itemId'])
        if item is None:
            raise ValueError(f"Предмет #{row['itemId']} недоступен в игре")
        if row.get('equip') and not item['canEquip']:
            raise ValueError(f"{item['name']}: для экипировки нужны опубликованная модель и профиль баланса")
        limit = item['maxStack']
        used += (row['quantity'] + limit - 1) // limit
    if used > BAG_SLOTS:
        raise ValueError(f'Набор занимает {used} ячеек; доступно {BAG_SLOTS}')
    return rows
