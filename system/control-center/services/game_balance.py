"""Canonical game balance authoring. Visual registries are independent.
JSON is the editable source; the immutable Luau registry is its projection.
"""
from __future__ import annotations
from copy import deepcopy
from services import skill_balance, monster_models, rarity_contract
import hashlib
import json
import math
from pathlib import Path
from threading import RLock
from tempfile import NamedTemporaryFile
import os

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / 'config/balance/gameplay.json'
OUTPUT = ROOT / 'src/shared/balance/BalanceRegistry.luau'
LOCK = RLock()
TYPES = ('dagger', 'sword', 'bigsword', 'bow', 'dualswords', 'axe')
RARITIES = rarity_contract.WEAPON_RARITIES
FIELDS = {
    'levels': {'hp': (1, 1000000), 'xpNext': (0, 100000000), 'attackBonus': (0, 1000000)},
    'weapons': {'level': (1, 35), 'damage': (0, 1000000), 'price': (0, 100000000),
                'attackSpeedDelta': (-100, 200), 'critChance': (0, 50), 'radius': (1, 420), 'arc': (1, 360),
                'upgradePrice': (0, 100000000)},
    'armor': {'level': (1, 100), 'hp': (0, 1000000), 'price': (0, 100000000), 'damage': (0, 1000000), 'attackSpeedDelta': (-100, 200), 'runSpeedDelta': (-100, 200), 'critChance': (0, 50)},
    'monsters': {'level': (1, 35), 'hp': (1, 1000000), 'damage': (0, 1000000),
                 'xp': (0, 100000000), 'critChance': (0, 50), 'attackRange': (1, 100), 'attackSpeed': (1, 400), 'attackDelayMs': (0, 5000), 'runSpeed': (1, 400), 'aggroRadiusStuds': (0, 10000)},
}
RULES = {'baseDamage': (0, 100000), 'baseDefense': (0, 100000), 'baseAttackSpeed': (25, 400), 'baseRunSpeed': (1, 400), 'critChance': (0, 50), 'maxCritChance': (1, 50), 'upgradePercent': (0, 100),
         'maxUpgrade': (0, 20), 'headshotMultiplier': (1, 5), 'critMultiplier': (1, 5)}


def number(v, lo, hi, label, integral=True):
    if type(v) not in (int, float) or not math.isfinite(v) or not lo <= v <= hi or (integral and int(v) != v):
        raise ValueError(f'{label}: expected {"integer" if integral else "number"} in {lo}..{hi}')
    return int(v) if integral else v


def validate(data):
    if not isinstance(data, dict) or set(data) != {'schemaVersion','rules','levels','weapons','armor','monsters','weaponBindings','monsterModels','monsterStub','test','skills','monsterLoot','monsterDebuffs'} or data['schemaVersion'] != 13:
        raise ValueError('Invalid balance schema')
    if not isinstance(data['rules'], dict) or set(data['rules']) != set(RULES):
        raise ValueError('Invalid rules')
    for field, (lo, hi) in RULES.items():
        number(data['rules'][field], lo, hi, field, field not in ('upgradePercent','headshotMultiplier','critMultiplier','critChance','maxCritChance'))
    if not isinstance(data['test'], dict) or set(data['test']) != {'x','y','z','yaw','maxGroup'}:
        raise ValueError('Invalid gameplay test configuration')
    for axis in ('x','y','z'): number(data['test'][axis], -100000, 100000, axis, False)
    number(data['test']['yaw'], -360, 360, 'yaw', False)
    number(data['test']['maxGroup'], 1, 12, 'maxGroup')
    counts = {'levels': 35, 'weapons': 35, 'armor': 8}
    reference_count = 2 * counts['levels']
    for group, fields in FIELDS.items():
        rows = data[group]
        if not isinstance(rows, list): raise ValueError(f'{group}: expected rows')
        if group == 'monsters':
            if not reference_count <= len(rows) <= 9999:
                raise ValueError('Monsters: 70 reference profiles required; max 9999 profiles')
        elif group == 'armor':
            if not counts[group] <= len(rows) <= 999: raise ValueError('Armor: retain calibration profiles; max 999 profiles')
        elif len(rows) != counts[group]:
            raise ValueError(f'{group}: expected {counts[group]} rows')
        for i, row in enumerate(rows, 1):
            extra = {'level'} if group == 'levels' else {'id'}
            if group == 'monsters':
                extra |= {'type','nameEn','nameRu','aggressive','deathChase','rarity'}
                if isinstance(row, dict) and 'combatType' in row: extra.add('combatType')
            if group == 'armor':
                extra |= {'name', 'rarity'}
            if group == 'weapons':
                extra |= {'type','rarity'}
                if isinstance(row, dict) and row.get('type') == 'dualswords': extra.add('recipe')
                if isinstance(row, dict) and row.get('type') == 'axe': extra.add('gatheringPower')
            if not isinstance(row, dict) or set(row) != set(fields) | extra:
                raise ValueError(f'{group}: invalid row {i}')
            if group == 'levels':
                if type(row['level']) is not int or row['level'] != i or (row['xpNext'] == 0) != (i == 35):
                    raise ValueError('Level sequence / cap invalid')
            else:
                prefix = {'weapons':'weapon','armor':'armor','monsters':'monster'}[group]
                if row['id'] != (f'monster_{i:04d}' if group == 'monsters' else f'{prefix}_{i:03d}'): raise ValueError(f'{group}: stable ID required')
            for field, (lo, hi) in fields.items():
                number(row[field], lo, hi, f'{group}.{i}.{field}', field not in ('radius','arc','critChance','aggroRadiusStuds','attackBonus'))
            if group == 'monsters':
                if row['rarity'] not in rarity_contract.MONSTER_PROFILES: raise ValueError('Invalid monster rarity')
                if type(row['aggressive']) is not bool: raise ValueError('Invalid monster aggressive flag')
                if type(row['deathChase']) is not bool: raise ValueError('Invalid monster Death Chase flag')
                for field in ('nameEn','nameRu'):
                    name = row[field]
                    if not isinstance(name,str) or len(name)>100 or name != name.strip() or any(ord(c)<32 for c in name):
                        raise ValueError('Invalid monster name')
                expected_type = 'melee' if i <= 35 else 'ranged'
                if row['type'] not in ('melee','ranged'):
                    raise ValueError('Invalid monster type')
                if i <= reference_count and (row['type'] != expected_type or row['level'] != (i - 1) % 35 + 1):
                    raise ValueError('Monster type / level sequence invalid')
                # Stable type is the numeric calibration lane, not the live AI behavior.
                combat_type = row.get('combatType', row['type'])
                if combat_type not in ('melee', 'ranged'):
                    raise ValueError('Invalid monster combat type')
                if combat_type == 'ranged' and row['attackRange'] < 8:
                    raise ValueError('Ranged attack range must be at least 8 studs')
            if group == 'armor' and (row['rarity'] not in RARITIES or not isinstance(row['name'],str) or not 1<=len(row['name'].strip())<=80):
                raise ValueError('Invalid armor name / rarity')
            if group == 'weapons' and (row['type'] not in TYPES or row['rarity'] not in RARITIES):
                raise ValueError('Invalid weapon type / rarity')
            if group == 'weapons' and row['type'] == 'axe':
                number(row['gatheringPower'], 1, 100, 'gatheringPower')
    validate_monster_loot(data)
    species = {}
    for row in data['monsters']:
        if not row['nameEn']: continue
        key = row['nameEn'].lower()
        value = (row['nameEn'], row['nameRu'], row['aggroRadiusStuds'], row['aggressive'], row['deathChase'])
        if species.setdefault(key, value) != value:
            raise ValueError('Monster species names / aggro must agree: ' + row['nameEn'])
    swords = {r['id']: r for r in data['weapons'] if r['type'] == 'sword'}
    for row in data['weapons']:
        if row['type'] != 'dualswords': continue
        recipe = row['recipe']
        if row['level'] < 30 or not isinstance(recipe, dict) or set(recipe) != {'swordId','quantity','fee'}:
            raise ValueError('Dualswords require B grade and a sword recipe')
        if not isinstance(recipe['swordId'], str) or recipe['swordId'] not in swords or swords[recipe['swordId']]['level'] != row['level']:
            raise ValueError('Dualswords recipe requires a sword of the same item level')
        number(recipe['quantity'], 2, 2, 'recipe.quantity')
        number(recipe['fee'], 0, 100000000, 'recipe.fee')
        if row['price'] != 2 * swords[recipe['swordId']]['price'] + recipe['fee']:
            raise ValueError('Dualswords price must match two swords plus recipe fee')
    if data['levels'][0]['attackBonus'] != 0 or any(b['attackBonus'] < a['attackBonus'] for a,b in zip(data['levels'], data['levels'][1:])):
        raise ValueError('Level Attack must start at zero and not decrease')
    if any(b['hp'] < a['hp'] for a,b in zip(data['levels'], data['levels'][1:])):
        raise ValueError('Player HP cannot decrease with level')
    for key, group in (('weaponBindings','weapons'),):
        ids = {r['id'] for r in data[group]}
        bindings = data[key]
        if not isinstance(bindings, dict) or len(bindings) > 4096:
            raise ValueError(f'Invalid {key}')
        for slug, identity in bindings.items():
            if not isinstance(slug,str) or not 1 <= len(slug) <= 64 or not all(c in 'abcdefghijklmnopqrstuvwxyz0123456789_' for c in slug) or not isinstance(identity,str) or identity not in ids:
                raise ValueError(f'Invalid {key} binding: {slug}')
    assignments = data['monsterModels']
    ids = {r['id'] for r in data['monsters']}
    if not isinstance(assignments, dict) or set(assignments) - ids or any(
            not isinstance(slug, str) or not monster_models.SLUG.fullmatch(slug) for slug in assignments.values()):
        raise ValueError('Invalid monster model assignments')
    if not isinstance(data['monsterStub'], str) or not monster_models.REF.fullmatch(data['monsterStub']):
        raise ValueError('Invalid monster stub reference')
    skill_balance.validate(data, number)
    validate_monster_debuffs(data)
    return data


def validate_monster_debuffs(data):
    profiles = {row['id'] for row in data['monsters']}
    skills = {row['id']: row['effect'] for row in data['skills'] if row['effect'] in skill_balance.DEBUFFS}
    assignments = data['monsterDebuffs']
    if not isinstance(assignments, dict) or set(assignments) - profiles:
        raise ValueError('Monster debuffs: unknown monster profile')
    for profile, entries in assignments.items():
        if not isinstance(entries, list) or len(entries) > len(skill_balance.DEBUFFS):
            raise ValueError('Monster debuffs: invalid entries for ' + profile)
        effects, total = set(), 0
        for row in entries:
            if not isinstance(row, dict) or set(row) != {'skillId', 'castMs', 'useChancePct', 'applyChancePct'}:
                raise ValueError('Monster debuffs: invalid row for ' + profile)
            sid = row['skillId']
            if not isinstance(sid, str) or sid not in skills or skills[sid] in effects:
                raise ValueError('Monster debuffs: unknown or duplicate effect for ' + profile)
            effects.add(skills[sid])
            number(row['castMs'], 100, 30000, 'Debuff cast ms')
            if type(row['castMs']) is not int:
                raise ValueError('Debuff cast ms must be an integer')
            total += number(row['useChancePct'], 0, 100, 'Debuff use chance', False)
            number(row['applyChancePct'], 0, 100, 'Debuff apply chance', False)
        if total > 100 + 1e-9:
            raise ValueError('Monster debuffs: total use chance exceeds 100% for ' + profile)


def validate_monster_loot(data):
    loot = data['monsterLoot']
    profile_ids = {row['id'] for row in data['monsters']}
    if not isinstance(loot, dict) or set(loot) - profile_ids:
        raise ValueError('Monster loot: unknown monster profile')
    for profile_id, entries in loot.items():
        if not isinstance(entries, list):
            raise ValueError('Monster loot: expected a list for ' + profile_id)
        seen = set()
        for row in entries:
            if not isinstance(row, dict) or set(row) != {'itemId', 'min', 'max', 'chancePct'}:
                raise ValueError('Monster loot: invalid row for ' + profile_id)
            item_id = number(row['itemId'], 1, 2_147_483_647, 'Monster loot item ID')
            if type(row['itemId']) is not int or item_id in seen:
                raise ValueError('Monster loot: duplicate or invalid item ID for ' + profile_id)
            seen.add(item_id)
            minimum = number(row['min'], 1, 9999, 'Monster loot minimum')
            maximum = number(row['max'], 1, 9999, 'Monster loot maximum')
            if type(row['min']) is not int or type(row['max']) is not int or minimum > maximum:
                raise ValueError('Monster loot: invalid quantity range')
            number(row['chancePct'], 0, 100, 'Monster loot chance', False)


def loot_references(data):
    return {(profile, row['itemId']) for profile, entries in data['monsterLoot'].items() for row in entries}


def validate_new_loot_items(previous, draft, catalog):
    added = loot_references(draft) - loot_references(previous)
    if not added:
        return
    if not isinstance(catalog, dict) or not isinstance(catalog.get('items'), list):
        raise ValueError('Registered item catalog unavailable; cannot add monster loot')
    if catalog.get('options', {}).get('runtimeProjectionReady') is False:
        raise ValueError('Item runtime projection is stale; export the catalog before adding monster loot')
    active = {r['id'] for r in catalog['items'] if type(r.get('id')) is int
              and not r.get('retired') and (r.get('slug') != 'gold' or (r['id'] == 61 and (r.get('kind'),r.get('subtype')) == ('currency','stack')))
              and (r.get('kind'), r.get('subtype')) != ('currency', 'wallet')}
    invalid = sorted({item_id for _, item_id in added} - active)
    if invalid:
        raise ValueError('Monster loot: unknown or retired item ID(s): ' + ', '.join(map(str, invalid)))


def loot_item_usage(data, item_id):
    return sorted(profile for profile, entries in data['monsterLoot'].items()
                  if any(row['itemId'] == item_id for row in entries))


def check_bindings(data, models, monsters):
    registered = {r['slug'] for r in models}
    profiles = {r['id'] for r in data['weapons']}
    for slug, identity in data['weaponBindings'].items():
        if slug not in registered or identity not in profiles:
            raise ValueError(f'{slug}: missing model or balance profile')
    # Retired visual references remain recoverable and resolve through the stub.
    # The API restricts newly selected values to registered catalog entries.


def _lua(value, depth=0):
    if isinstance(value, bool): return str(value).lower()
    if isinstance(value, (int,float)): return str(value)
    if isinstance(value,str): return json.dumps(value, ensure_ascii=False)
    if isinstance(value,(dict,list)):
        pairs = ([(f'[{json.dumps(k)}] = ',v) for k,v in sorted(value.items())] if isinstance(value,dict) else [('',v) for v in value])
        if not pairs: return 'table.freeze({})'
        return 'table.freeze({\n' + ''.join('    '*(depth+1)+key+_lua(v,depth+1)+',\n' for key,v in pairs) + '    '*depth+'})'
    raise ValueError('Unsupported registry value')


def render(data):
    projection = deepcopy(validate(data))
    projection['rarityTiers'] = list(rarity_contract.TIERS)
    return '-- Generated from config/balance/gameplay.json. Edit Database, not this file.\nreturn '+_lua(projection)+'\n'


def migrate_saved_monster_delays(data):
    """Prepare a historic snapshot for explicit restore; never modify its source."""
    if not isinstance(data, dict) or not isinstance(data.get('monsters'), list):
        raise ValueError('Invalid balance snapshot')
    normalized = deepcopy(data)
    if normalized.get('schemaVersion') == 6:
        normalized['schemaVersion'] = 7
        normalized.setdefault('monsterLoot', {})
    if normalized.get('schemaVersion') == 7:
        normalized['schemaVersion'] = 8
        normalized.pop('skilledMonsters', None)
        normalized['test'].pop('skilledEnabled', None)
        normalized['rules'].pop('monsterCastSeconds', None)
    if normalized.get('schemaVersion') == 8:
        normalized['schemaVersion'] = 9
        for row in normalized['monsters']:
            amount = row.pop('gold', 0)
            if amount:
                number(amount, 1, 9999, 'Legacy monster gold')
                entries = normalized['monsterLoot'].setdefault(row['id'], [])
                if any(drop['itemId'] == 61 for drop in entries):
                    raise ValueError('Snapshot contains both monster Gold and loot Gold')
                entries.insert(0, {'itemId':61,'min':int(amount),'max':int(amount),'chancePct':100})
    if normalized.get('schemaVersion') == 9:
        normalized['schemaVersion'] = 10
        normalized['monsterDebuffs'] = {}
    if normalized.get('schemaVersion') == 10:
        skill_balance.migrate_periodic_rates(normalized, number)
        normalized['schemaVersion'] = 11
    if normalized.get('schemaVersion') == 11:
        for row in normalized['monsters']: row['rarity'] = 'common'
        normalized.pop('monsterRarityOffsets', None)
        normalized['schemaVersion'] = 12
    if normalized.get('schemaVersion') == 12:
        from services.monster_identity import migrate_balance
        normalized = migrate_balance(normalized)
        normalized['schemaVersion'] = 13
    for row in normalized['monsters']:
        if not isinstance(row, dict):
            raise ValueError('Invalid monster row in balance snapshot')
        row.setdefault('attackDelayMs', 300)
    skill_balance.migrate_graded_buffs(normalized)
    for row in normalized.get('armor', []):
        for k,v in dict(name='Calibration '+row['id'], rarity='common', damage=0, attackSpeedDelta=0, runSpeedDelta=0, critChance=0).items(): row.setdefault(k,v)
    return normalized


def migrate_saved_rarities(data):
    """Translate historical data before rendering; normal editor writes stay strict."""
    normalized = migrate_saved_monster_delays(data)
    for row in normalized['weapons']:
        row['rarity'] = rarity_contract.canonical(row['rarity'], RARITIES, rarity_contract.LEGACY_WEAPON)
    return validate(normalized)


def digest(data):
    return hashlib.sha256(json.dumps(data,sort_keys=True,separators=(',',':')).encode()).hexdigest()


def load(root=None):
    source = SOURCE if root is None else root / 'config/balance/gameplay.json'
    output = OUTPUT if root is None else root / 'src/shared/balance/BalanceRegistry.luau'
    with LOCK:
        data = validate(json.loads(source.read_text(encoding='utf-8')))
        if output.read_text(encoding='utf-8') != render(data):
            raise ValueError('Balance source and runtime registry differ; restore matching versions')
        return data


def monster_spawn_defaults(data, monster):
    row = monster_models.primary(data, monster['slug']) if data is not None else None
    behavior = row if row is not None else (monster.get('behavior') or {})
    return {'aggressive': behavior.get('aggressive') is True,
            'aggroRadiusStuds': float(behavior.get('aggroRadiusStuds', 16))}


def atomic(path, content):
    with NamedTemporaryFile('w',encoding='utf-8',newline='\n',dir=path.parent,delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(content); f.flush(); os.fsync(f.fileno())
        except BaseException:
            temp.unlink(missing_ok=True); raise
    try: os.replace(temp,path)
    finally: temp.unlink(missing_ok=True)


def save(data, expected, models, monsters):
    with LOCK:
        previous = load()
        if digest(previous) != expected: raise ValueError('Balance changed elsewhere; refresh')
        data = validate(data)
        if len(data['armor']) < len(previous['armor']):
            raise ValueError('Armor deletion is not supported; existing IDs must be preserved')
        if len(data['monsters']) < len(previous['monsters']):
            raise ValueError('Monster deletion is not supported; existing IDs must be preserved')
        check_bindings(data, models, monsters)
        old_source = SOURCE.read_text(encoding='utf-8')
        old_output = OUTPUT.read_text(encoding='utf-8')
        backup = SOURCE.with_name('gameplay.previous.json')
        atomic(backup, old_source)
        try:
            atomic(SOURCE,json.dumps(data,ensure_ascii=False,indent=2)+'\n')
            atomic(OUTPUT,render(data))
        except BaseException:
            atomic(SOURCE,old_source); atomic(OUTPUT,old_output); raise
        return data


def sync_monster_aggro(changes, models, monsters):
    if not isinstance(changes, list) or not 1 <= len(changes) <= 70:
        raise ValueError('Invalid species changes')
    with LOCK:
        data = load()
        revision = digest(data)
        seen = set()
        for entry in changes:
            if not isinstance(entry, dict) or set(entry) != {'nameEn','oldRadius','oldAggressive','radius','aggressive'}:
                raise ValueError('Invalid species change')
            name = entry['nameEn']
            if not isinstance(name, str) or not name or name in seen:
                raise ValueError('Invalid or duplicate species')
            seen.add(name)
            number(entry['oldRadius'], 0, 10000, 'old aggro radius', False)
            if type(entry['oldAggressive']) is not bool: raise ValueError('Invalid old aggressive flag')
            rows = [r for r in data['monsters'] if r['nameEn'] == name]
            if not rows or any(r['aggroRadiusStuds'] != entry['oldRadius'] or r['aggressive'] is not entry['oldAggressive'] for r in rows):
                raise ValueError('Species changed elsewhere; refresh: ' + name)
            radius = number(entry['radius'], 0, 10000, 'aggro radius', False)
            if type(entry['aggressive']) is not bool: raise ValueError('Invalid aggressive flag')
            for row in rows:
                row.update(aggroRadiusStuds=radius, aggressive=entry['aggressive'])
        return save(data, revision, models, monsters)
