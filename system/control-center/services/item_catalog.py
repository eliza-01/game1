"""Canonical item templates, independent of physical assets and player ownership."""
from __future__ import annotations

import json
import re
from pathlib import Path
from threading import RLock

from .sound_timelines import atomic_text
from .registered_item_projection import REGISTERED_SCHEMA

MANIFEST = 'assets/manifests/items.json'
RUNTIME = 'src/shared/items/ItemCatalog.luau'
SUBTYPES = ('raw', 'processed', 'component')
KINDS = ('material', 'weapon', 'tool', 'armor', 'currency')
EQUIPMENT_KINDS = ('weapon', 'tool', 'armor')
EQUIPMENT_FIELDS = {'modelSlug', 'balanceId'}
# Existing semantic consumer keys in Interface / Icons (not Roblox asset IDs).
ICON_GROUPS = {
    'Materials': ('wood', 'planks', 'iron_ore', 'steel', 'crystal_ore'),
    'Weapons': ('rusty_sword', 'rusty_dagger', 'rusty_greatsword', 'rusty_bow',
                'rusty_sabre', 'rusty_club', 'rusty_fist_blade'),
    'Supplies': ('arrow_quiver', 'potion'),
    'Upgrade scrolls': tuple('upgrade_scroll_'+grade for grade in ('d','c','b','a','s','s_plus','ss','ss_plus','sss','sss_plus')),
    'Armor': ('armor_solar_aegis',),
    'Tools': ('newbie_axe', 'newbie_pickaxe', 'newbie_shovel'),
    'Food': ('blueberry', 'chicken_roasted', 'fried_eggs', 'soup', 'strawberry', 'vegetable_salad', 'white_berry', 'meal'),
    'Ingredients': ('cabbage', 'carrot', 'chicken_raw', 'cucumber', 'eggs', 'meat', 'onion', 'pumpkin', 'radish', 'tomato', 'potato'),
    'Keys': ('chest_key', 'house_key'),
    'Currency': ('Coins',),
}
ICON_KEYS = ('',) + tuple(key for keys in ICON_GROUPS.values() for key in keys)
FLAGS = ('tradeable', 'droppable', 'destroyable', 'sellable', 'depositable')
FIELDS = {'slug', 'name', 'description', 'kind', 'subtype', 'iconKey', 'weightGrams', 'referencePrice', 'maxStack', 'permissions'}
MAX_ID = 2_147_483_647
MAX_RESTORE_HP = 10_000


def text(value, field, limit, required=True):
    if not isinstance(value, str):
        raise ValueError(f'{field} must be text')
    value = value.strip()
    if (required and not value) or len(value) > limit or any(ord(c) < 32 or ord(c) == 127 or 0xD800 <= ord(c) <= 0xDFFF for c in value):
        raise ValueError(f'{field}: expected single-line text up to {limit} characters')
    return value


def integer(value, field, low, high):
    if type(value) is not int or not low <= value <= high:
        raise ValueError(f'{field}: expected integer {low}..{high}')
    return value


def normalize(row):
    if not isinstance(row, dict) or row.get('kind') not in KINDS:
        raise ValueError('Choose a supported item type')
    kind = row['kind']
    required = FIELDS | EQUIPMENT_FIELDS if kind in EQUIPMENT_KINDS else FIELDS
    if set(row) != required and not (kind == 'material' and set(row) == required | {'use'}):
        raise ValueError('Item requires exactly the supported template fields')
    slug = text(row['slug'], 'slug', 64)
    if not re.fullmatch(r'[a-z][a-z0-9]*(?:_[a-z0-9]+)*', slug):
        raise ValueError('slug must be canonical lower snake_case')
    if (slug == 'gold') != (kind == 'currency'):
        raise ValueError('Gold is reserved for currency records')
    subtypes = SUBTYPES if kind == 'material' else ('wallet','stack') if kind == 'currency' else ('equipment',)
    if row['subtype'] not in subtypes:
        raise ValueError('Item subtype does not match its type')
    if row['iconKey'] not in ICON_KEYS:
        raise ValueError('Choose an existing item icon key or leave it unassigned')
    permissions = row['permissions']
    if not isinstance(permissions, dict) or set(permissions) != set(FLAGS) or any(type(v) is not bool for v in permissions.values()):
        raise ValueError('Item permissions must be explicit booleans')
    result = dict(slug=slug, name=text(row['name'], 'name', 80), description=text(row['description'], 'description', 240, False),
                kind=kind, subtype=row['subtype'], iconKey=row['iconKey'],
                weightGrams=integer(row['weightGrams'], 'weightGrams', 0, 1_000_000_000),
                referencePrice=integer(row['referencePrice'], 'referencePrice', 0, MAX_ID),
                maxStack=integer(row['maxStack'], 'maxStack', 1, 1_000_000),
                permissions={k: permissions[k] for k in FLAGS})
    if kind == 'currency' and result['subtype'] == 'wallet' and (result['iconKey'] != 'Coins' or result['weightGrams'] != 0
                              or result['referencePrice'] != 0 or result['maxStack'] != 1
                              or any(result['permissions'].values())):
        raise ValueError('Wallet currency is a reference, never a stack or payment')
    if 'use' in row:
        use = row['use']
        if not isinstance(use, dict):
            raise ValueError('Choose an item use effect')
        if use == {'effect': 'pending'}:
            result['use'] = {'effect': 'pending'}
        elif set(use) == {'effect', 'amount'} and use['effect'] == 'restore_hp':
            result['use'] = {'effect': 'restore_hp',
                             'amount': integer(use['amount'], 'HP restored', 1, MAX_RESTORE_HP)}
        else:
            raise ValueError('Choose a supported item use effect')
    if kind in EQUIPMENT_KINDS:
        if result['maxStack'] != 1:
            raise ValueError('Equipment must have a stack limit of one')
        result['modelSlug'] = text(row['modelSlug'], 'modelSlug', 64, False)
        result['balanceId'] = text(row['balanceId'], 'balanceId', 64, False)
    return result


def require_effect(item):
    if item.get('use', {}).get('effect') == 'pending':
        raise ValueError('Set an effect before publishing a usable item')


def require_publishable(item):
    if item['kind'] == 'currency' and item['subtype'] == 'wallet':
        raise ValueError('Wallet currency is reference-only and cannot enter the runtime item catalog')
    require_effect(item)


def validate(data):
    if not isinstance(data, dict) or set(data) != {'schemaVersion', 'revision', 'items'} or type(data['schemaVersion']) is not int or data['schemaVersion'] not in (1, REGISTERED_SCHEMA):
        raise ValueError('Invalid item manifest schema')
    revision = integer(data['revision'], 'revision', 1, MAX_ID)
    if not isinstance(data['items'], list):
        raise ValueError('items must be a list')
    schema_version = data['schemaVersion']
    ids, slugs, skus, rows = set(), set(), set(), []
    for row in data['items']:
        if not isinstance(row, dict) or 'id' not in row:
            raise ValueError('Invalid item record')
        item_id = integer(row['id'], 'id', 1, MAX_ID)
        retired = row.get('retired', False)
        if type(retired) is not bool:
            raise ValueError('Invalid item retirement state')
        fields = {'id', 'retired'}
        if schema_version == REGISTERED_SCHEMA:
            fields.add('sku')
        item = normalize({k: v for k, v in row.items() if k not in fields})
        require_publishable(item)
        if schema_version == REGISTERED_SCHEMA:
            sku = row.get('sku')
            prefix = {'material': 'MAT', 'weapon': 'WPN', 'tool': 'TOOL', 'armor': 'ARM', 'currency': 'CUR'}[item['kind']]
            if not isinstance(sku,str) or not re.fullmatch(prefix+r'-[0-9]{6,12}',sku) or sku in skus:
                raise ValueError('Invalid or duplicate registered SKU')
            skus.add(sku)
            item['sku'] = sku
        if retired:
            item['retired'] = True
        if item_id in ids or item['slug'] in slugs:
            raise ValueError('Duplicate item ID or slug')
        ids.add(item_id); slugs.add(item['slug'])
        rows.append(dict(id=item_id, **item))
    return {'schemaVersion': schema_version, 'revision': revision, 'items': sorted(rows, key=lambda x: x['id'])}


def encoded(data):
    return json.dumps(validate(data), ensure_ascii=False, indent=2, allow_nan=False) + '\n'


def compiled(data):
    # Use the same JSON -> Luau projection convention as SoundEnvironmentData.
    data = validate(data)
    payload = json.dumps(data['items'], ensure_ascii=False, separators=(',', ':'), allow_nan=False)
    eq = '='
    while ']'+eq+']' in payload:
        eq += '='
    return ('-- Generated from assets/manifests/items.json. Do not edit.\n'
            'local HttpService = game:GetService("HttpService")\n'
            'local rows = HttpService:JSONDecode(['+eq+'['+payload+']'+eq+'])\n'
            'local byId, bySlug = {}, {}\n'
            'for _, item in ipairs(rows) do\n'
            '    table.freeze(item.permissions)\n'
            '    if item.use then table.freeze(item.use) end\n'
            '    table.freeze(item)\n'
            '    byId[item.id] = item\n'
            '    bySlug[item.slug] = item\n'
            'end\n'
            'table.freeze(rows)\n'
            'return table.freeze({\n'
            + ('    SchemaVersion = 2,\n' if data['schemaVersion'] == REGISTERED_SCHEMA else '')
            + '    Get = function(id) return byId[id] end,\n' 
            '    GetBySlug = function(slug) return bySlug[slug] end,\n'
            '    GetAll = function() return rows end,\n'
            '})\n')


class ItemCatalog:
    def __init__(self, root):
        self.root = Path(root)
        self.lock = RLock()

    def load(self, registered=False):
        data = validate(json.loads((self.root / MANIFEST).read_text(encoding='utf-8')))
        if registered and data['schemaVersion'] != REGISTERED_SCHEMA:
            raise ValueError('Registered inventory export (v2) is missing: update the catalog Host Agent and export before building')
        return data

    def snapshot(self):
        with self.lock:
            return dict(self.load(), options={'subtypes': list(SUBTYPES), 'iconKeys': list(ICON_KEYS),
                                              'iconGroups': {name: list(keys) for name, keys in ICON_GROUPS.items()},
                                              'permissions': list(FLAGS), 'maxRestoreHp': MAX_RESTORE_HP})

    def save(self, payload):
        with self.lock:
            if not isinstance(payload, dict) or set(payload) != {'revision', 'id', 'item'}:
                raise ValueError('Save requires revision, id (null for new) and item')
            data = self.load()
            if data['schemaVersion'] == REGISTERED_SCHEMA:
                raise ValueError('Registered stock is generated from the PostgreSQL item registry')
            if type(payload['revision']) is not int or payload['revision'] != data['revision']:
                raise ValueError('Item catalog changed; refresh before saving')
            item = normalize(payload['item'])
            rows = data['items']
            if payload['id'] is None:
                item_id = integer(max((x['id'] for x in rows), default=0)+1, 'id', 1, MAX_ID)
            else:
                item_id = integer(payload['id'], 'id', 1, MAX_ID)
                old = next((x for x in rows if x['id'] == item_id), None)
                if old is None or old['slug'] != item['slug']:
                    raise ValueError('Unknown item or attempt to change immutable slug')
            if any(x['slug'] == item['slug'] and x['id'] != item_id for x in rows):
                raise ValueError('Item slug is already registered')
            new = dict(id=item_id, **item)
            updated = validate(dict(data, revision=data['revision']+1, items=[x for x in rows if x['id'] != item_id]+[new]))
            # Both outputs are atomic files. A crash between writes is caught by
            # verify.py and Runtime preflight; startup regenerates the projection.
            atomic_text(self.root / MANIFEST, encoded(updated))
            atomic_text(self.root / RUNTIME, compiled(updated))
            return dict(self.snapshot(), savedId=item_id)

    def export(self):
        with self.lock:
            atomic_text(self.root / RUNTIME, compiled(self.load()))

    def verify(self, registered=False):
        with self.lock:
            data = self.load(registered=registered)
            if (self.root / RUNTIME).read_text(encoding='utf-8') != compiled(data):
                raise ValueError('ItemCatalog projection is stale; restart Control Center and sync Studio')
            return data
