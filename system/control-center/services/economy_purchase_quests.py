"""Inventory-backed quest milestone; no Roblox roster dual write."""
import json
import re

from .economy_inventory import Rejected, _amounts, _owner
from .registered_item_projection import registered_rows

BUDGET = "__material_budget"


def _id(value, limit=64):
    if not isinstance(value, str) or len(value) > limit or not re.fullmatch(r'[a-z0-9][a-z0-9_]*', value):
        raise ValueError('invalid quest identity')
    return value


class PurchaseQuests:
    def __init__(self, inventory):
        self.inventory = inventory

    def advance(self, owner, quest_id, shop_id, target_npc_id, materials=None):
        character, account = _owner(*owner)
        quest_id, shop_id, target_npc_id = _id(quest_id), _id(shop_id), _id(target_npc_id, 80)
        accept = materials is not None
        if accept:
            materials = _amounts(materials)
            if not materials:
                raise ValueError('empty quest reward')
        with self.inventory.database.connect() as db:
            # Same catalog-before-owner lock order as inventory.adjust; preserve
            # one owner even if the request races another server or shop debit.
            db.execute('SELECT revision FROM economy_catalog_state WHERE singleton FOR SHARE')
            if accept:
                db.execute('INSERT INTO economy_inventories (character_id, account_id) VALUES (%s, %s) '
                           'ON CONFLICT DO NOTHING', (character, account))
            ownership = self.inventory._find_owner(db, character, account)
            if not ownership:
                return {'ok': False, 'error': 'quest_not_accepted'}
            row = db.execute('SELECT shop_id, target_npc_id, completed_at FROM economy_purchase_quests '
                             'WHERE character_id = %s AND quest_id = %s', (character, quest_id)).fetchone()
            if row:
                if row['shop_id'] != shop_id or row['target_npc_id'] != target_npc_id:
                    return {'ok': False, 'error': 'quest_binding_changed'}
                complete = row['completed_at'] is not None
                if not accept and not complete:
                    db.execute('UPDATE economy_purchase_quests SET completed_at = GREATEST(clock_timestamp(), accepted_at) '
                               'WHERE character_id = %s AND quest_id = %s', (character, quest_id))
                return {'ok': True, 'stage': 'complete' if complete or not accept else 'accepted',
                        'granted': False, 'changed': not accept and not complete}
            if not accept:
                return {'ok': False, 'error': 'quest_not_accepted'}
            chapter, separator, _tool = quest_id.partition('__')
            if separator and db.execute('SELECT 1 FROM economy_purchase_quests WHERE character_id=%s AND quest_id=%s',
                                        (character, chapter+BUDGET)).fetchone():
                return {'ok': False, 'error': 'quest_budget_active'}
            item_defs = registered_rows(db,materials)
            if {r['item_id'] for r in item_defs if r['kind'] == 'material'} != materials.keys():
                return {'ok': False, 'error': 'quest_material_invalid'}
            try:
                # A failed capacity check or retirement must not claim the reward.
                # A later acceptance can retry after the inventory is freed.
                with db.transaction():
                    self.inventory._commit(db, [((character, account), {}, materials)], False, active_only=True)
                    db.execute('INSERT INTO economy_purchase_quests '
                               '(character_id, quest_id, shop_id, target_npc_id, materials) '
                               'VALUES (%s, %s, %s, %s, %s::jsonb)',
                               (character, quest_id, shop_id, target_npc_id, json.dumps(materials)))
            except Rejected as exc:
                return {'ok': False, 'error': str(exc)}
            return {'ok': True, 'stage': 'accepted', 'granted': True, 'changed': True}

    def budget(self, owner, quest_id, shop_id, target_npc_id, target, history):
        """Mutate one entitlement atomically; previous receipts, never bag contents, offset the target."""
        character, account = _owner(*owner)
        quest_id, shop_id, target_npc_id = _id(quest_id), _id(shop_id), _id(target_npc_id, 80)
        key = _id(quest_id + BUDGET)
        if '__' in quest_id or not isinstance(history, list) or not 1 <= len(history) <= 16:
            raise ValueError('invalid quest budget history')
        history = [_id(value) for value in history]
        if (len(set(history)) != len(history) or key in history
                or any(not value.startswith(quest_id+'__') or len(value) <= len(quest_id)+2 for value in history)):
            raise ValueError('invalid quest budget history')
        target = _amounts(target)
        if not target:
            raise ValueError('empty quest budget')
        with self.inventory.database.connect() as db:
            db.execute('SELECT revision FROM economy_catalog_state WHERE singleton FOR SHARE')
            self.inventory._lock_owners(db, [(character,account)])
            rows = db.execute('SELECT quest_id,shop_id,target_npc_id,materials,completed_at '
                              'FROM economy_purchase_quests WHERE character_id=%s AND quest_id=ANY(%s)',
                              (character,[key,*history])).fetchall()
            totals, issued = {}, {}
            for row in rows:
                if row['shop_id'] != shop_id or row['target_npc_id'] != target_npc_id:
                    return {'ok':False,'error':'quest_binding_changed'}
                for item, amount in row['materials'].items():
                    ident = int(item)
                    totals[ident] = totals.get(ident,0) + amount
                    if row['quest_id'] == key:
                        issued[ident] = amount
            delta = {item:amount-totals.get(item,0) for item,amount in target.items() if amount>totals.get(item,0)}
            if not delta:
                return {'ok':True,'stage':'accepted' if any(r['completed_at'] is None for r in rows) else 'complete',
                        'deltas':[]}
            try:
                with db.transaction():
                    defs = registered_rows(db,delta)
                    if {row['item_id'] for row in defs if row['kind'] == 'material'} != delta.keys():
                        raise Rejected('quest_material_invalid')
                    self.inventory._commit(db, [((character,account),{},delta)], False, active_only=True)
                    for item, amount in delta.items():
                        issued[item] = issued.get(item,0) + amount
                    db.execute("""
                        INSERT INTO economy_purchase_quests (character_id,quest_id,shop_id,target_npc_id,materials)
                        VALUES (%s,%s,%s,%s,%s::jsonb)
                        ON CONFLICT (character_id,quest_id) DO UPDATE SET materials=EXCLUDED.materials,completed_at=NULL
                    """, (character,key,shop_id,target_npc_id,json.dumps(issued)))
            except Rejected as exc:
                return {'ok':False,'error':str(exc),'confirmed':bool(rows)}
            return {'ok':True,'stage':'accepted','deltas':[{'itemId':item,'amount':amount}
                    for item,amount in delta.items()]}
