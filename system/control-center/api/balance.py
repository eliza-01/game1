from contextlib import nullcontext
from mnpc_asset_naming import model_slug, species_slug, model_variant
from services import game_balance as balance
from services import balance_patch_logs, monster_models, rarity_contract


def snapshot(deps):
    data = balance.load()
    weapons = [{'slug': r['slug'], 'type': r['weapon_type']} for r in deps['weapons'].snapshot()['items']]
    def models(key, kind):
        result = []
        spawns = deps.get('monster_spawns' if kind == 'monster' else 'npc_spawns')
        for r in deps[key].snapshot()['items']:
            model = {'slug': r['slug'], 'name': r.get('name_en', r['slug']), 'status': r.get('status', ''), 'kind': kind,
                     'modelSlug': model_slug(r['slug']), 'speciesSlug': species_slug(r['slug']), 'modelVariant': model_variant(r['slug'])}
            if spawns:
                ready = spawns.readiness(r['slug'])
                model['ready'] = ready['ready'] and monster_models.REQUIRED_SLOTS.issubset(ready['publishedAnimationSlots'])
            result.append(model)
        return result
    monsters = models('monsters', 'monster')
    npcs = models('npcs', 'npc') if 'npcs' in deps else []
    return {'balance': data, 'revision': balance.digest(data), 'weaponModels': weapons, 'monsterModels': monsters, 'stubModels': monsters + npcs,
            'rarityTiers': list(rarity_contract.TIERS), 'weaponRarities': list(rarity_contract.WEAPON_RARITIES), 'monsterRarities': list(rarity_contract.MONSTER_PROFILES),
            'monsterFieldLimits': {key: {'min': lo, 'max': hi, 'integer': key not in ('critChance','aggroRadiusStuds')} for key,(lo,hi) in balance.FIELDS['monsters'].items()}}


def read(path, deps):
    if path == '/api/balance/logs':
        try: return 200, balance_patch_logs.load()
        except (ValueError, OSError) as error: return 500, {'error': str(error)}
    if path != '/api/balance': return None
    try: return 200, snapshot(deps)
    except (ValueError,OSError) as error: return 500, {'error': str(error)}


def write(path, body, deps):
    if path not in ('/api/balance', '/api/balance/monster-aggro'): return None
    try:
        payload = body()
        if not isinstance(payload,dict): raise ValueError('Invalid balance request')
        if path == '/api/balance/monster-aggro':
            balance.sync_monster_aggro(payload.get('changes'),deps['weapons'].snapshot()['items'],deps['monsters'].snapshot()['items'])
            return 200, {'ok': True}
        draft = balance.validate(payload.get('balance'))
        items = deps.get('items')
        with getattr(items, 'lock', nullcontext()):
            previous = balance.load()
            if balance.loot_references(draft) - balance.loot_references(previous):
                if items is None:
                    raise ValueError('Registered item catalog unavailable; cannot add monster loot')
                balance.validate_new_loot_items(previous, draft, items.snapshot())
            catalog = snapshot(deps)
            allowed = {r['slug'] for r in catalog['monsterModels']}
            for identity, slug in draft['monsterModels'].items():
                if slug != previous['monsterModels'].get(identity) and slug not in allowed:
                    raise ValueError('Unknown monster model: ' + slug)
            if draft['monsterStub'] != previous['monsterStub'] and draft['monsterStub'] not in {
                    r['kind'] + ':' + r['slug'] for r in catalog['stubModels']}:
                raise ValueError('Unknown stub model')
            weapon_rows=deps['weapons'].snapshot()['items']; monster_rows=deps['monsters'].snapshot()['items']
            if items is not None and draft['armor']!=previous['armor'] and hasattr(items,'sync_armor_balances'):
                with balance.LOCK:
                    committed=False
                    try:
                        with items.database.connect() as db:
                            items._state(db,lock=True)
                            items.sync_armor_balances(db,draft['armor'])
                            balance.save(draft,payload.get('revision'),weapon_rows,monster_rows)
                            committed=True
                    except Exception:
                        if committed: balance.save(previous,balance.digest(draft),weapon_rows,monster_rows)
                        raise
            else:
                balance.save(draft,payload.get('revision'),weapon_rows,monster_rows)
            return 200, snapshot(deps)
    except (ValueError,TypeError) as error:
        return (409 if 'changed elsewhere' in str(error) else 400), {'error': str(error)}
    except (OSError, RuntimeError) as error: return 500, {'error': str(error)}
