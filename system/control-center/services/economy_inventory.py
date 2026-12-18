"""Durable inventory writes. Callers authorize the source before submitting."""
import hashlib
import json
import re
from uuid import NAMESPACE_URL, UUID, uuid4, uuid5

from .shop_exchange_contract import ownership
from .registered_item_projection import registered_rows


class Rejected(ValueError):
    pass


def _uuid(value):
    try:
        return str(UUID(value))
    except (ValueError, AttributeError, TypeError) as exc:
        raise ValueError('invalid identifier') from exc


def _owner(character, account):
    if type(account) is not int or not 1 <= account < 2**53:
        raise ValueError('invalid account')
    identity = str(uuid5(NAMESPACE_URL, f'game1:roster:{account}:legacy')) if character == 'legacy' else _uuid(character)
    return identity, account


def _amounts(values):
    if not isinstance(values, dict) or len(values) > 100:
        raise ValueError('invalid items')
    if any(type(key) is not int or not 1 <= key < 2**31 or type(amount) is not int
           or not 1 <= amount <= 1_000_000 for key, amount in values.items()):
        raise ValueError('invalid items')
    return dict(sorted(values.items()))


class EconomyInventory:
    def __init__(self, database, capacity, protection=None, currency_stack=False):
        if type(capacity) is not int or not 1 <= capacity <= 1000:
            raise ValueError('invalid capacity')
        self.database = database
        self.capacity = capacity
        # A server-owned adapter reads committed protection under this transaction's roster lock.
        # Nothing in the HTTP request can set this policy or provide a list of protected instances.
        self.protection = protection
        # The shared backend cannot spend/issue inventory currency until roster wallet
        # migration and durable ownership transport are explicitly enabled.
        self.currency_stack = currency_stack is True

    def snapshot(self, character, account):
        character, account = _owner(character, account)
        with self.database.connect() as db:
            row = self._find_owner(db, character, account)
            return self._snapshot(db, character, row['revision'] if row else 0)

    @staticmethod
    def _find_owner(db, character, account):
        row = db.execute('SELECT account_id, revision FROM economy_inventories '
                         'WHERE character_id = %s FOR UPDATE', (character,)).fetchone()
        if row and row['account_id'] != account:
            raise Rejected('owner_mismatch')
        return row

    @staticmethod
    def _snapshot(db, character, revision):
        rows = db.execute('SELECT slot, item_id AS "itemId", quantity, instance_id::text AS "instanceId" '
                          'FROM economy_inventory_slots WHERE character_id = %s ORDER BY slot',
                          (character,)).fetchall()
        return {'revision': revision, 'items': rows}

    def adjust(self, operation_id, source, character, account, take, give):
        if source == 'npc-shop':
            return self.purchase(operation_id, character, account, take, give)
        owner = _owner(character, account)
        debits, credits = _amounts(take), _amounts(give)
        if not (debits or credits):
            raise ValueError('empty operation')
        return self._apply(operation_id, source, [(owner, debits, credits)], False)

    def purchase(self, operation_id, character, account, take, give):
        """Trusted NPC caller resolves its bound offer against the published item catalog."""
        owner = _owner(character, account)
        debits, credits = _amounts(take), _amounts(give)
        if not (debits and credits):
            raise ValueError('NPC shop requires ingredients and a product')
        # Preserve digest/receipt compatibility with the earlier authenticated npc-shop adjust.
        return self._apply(operation_id, 'npc-shop', [(owner, debits, credits)], False, shop=True)

    def exchange(self, operation_id, source, first, second, first_offer, second_offer):
        first, second = _owner(*first), _owner(*second)
        sent, received = _amounts(first_offer), _amounts(second_offer)
        if first[0] == second[0] or not (sent or received):
            raise ValueError('invalid exchange')
        return self._apply(operation_id, source,
                           [(first, sent, received), (second, received, sent)], True)

    def _apply(self, operation_id, source, changes, exchange, shop=False):
        changes = sorted(changes)
        return self._record(operation_id, source, {'changes': changes, 'exchange': exchange},
                            [owner[0] for owner, _, _ in changes],
                            lambda db: self._commit(db, changes, exchange, active_only=shop, shop=shop))

    def transfer_instance(self, operation_id, source, sender, recipient, instance_id):
        sender, recipient = _owner(*sender), _owner(*recipient)
        instance_id = _uuid(instance_id)
        if sender[0] == recipient[0]:
            raise ValueError('invalid transfer')
        request = {'sender': sender, 'recipient': recipient, 'instanceId': instance_id}
        return self._record(operation_id, source, request, [sender[0], recipient[0]],
                            lambda db: self._move_instance(db, sender, recipient, instance_id))

    def _record(self, operation_id, source, operation, characters, commit):
        operation_id = _uuid(operation_id)
        if not isinstance(source, str) or not re.fullmatch(r'[a-z0-9][a-z0-9_:.-]{0,95}', source):
            raise ValueError('invalid source')
        request = json.dumps(dict(operation, source=source), sort_keys=True, separators=(',', ':'))
        digest = hashlib.sha256(request.encode()).hexdigest()
        with self.database.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(hashtextextended(%s, 824))', (operation_id,))
            previous = db.execute('SELECT request_hash, result FROM economy_operations WHERE operation_id = %s',
                                  (operation_id,)).fetchone()
            if previous:
                if previous['request_hash'] != digest:
                    raise ValueError('operation_conflict')
                return previous['result']
            try:
                with db.transaction():
                    # Serialize catalog publication with ownership validation.
                    db.execute('SELECT revision FROM economy_catalog_state WHERE singleton FOR SHARE')
                    result = commit(db)
            except Rejected as error:
                result = {'ok': False, 'error': str(error)}
            db.execute('INSERT INTO economy_operations (operation_id, request_hash, source, request, result) '
                       'VALUES (%s, %s, %s, %s::jsonb, %s::jsonb)',
                       (operation_id, digest, source, request, json.dumps(result)))
            for character in characters:
                db.execute('INSERT INTO economy_operation_characters VALUES (%s, %s)', (character, operation_id))
            return result

    def _lock_owners(self, db, owners):
        revisions = {}
        for character, account in sorted(owners):
            db.execute('INSERT INTO economy_inventories (character_id, account_id) VALUES (%s, %s) '
                       'ON CONFLICT DO NOTHING', (character, account))
            revisions[character] = self._find_owner(db, character, account)['revision']
        return revisions

    def _finish(self, db, revisions):
        snapshots = {}
        for character, revision in revisions.items():
            db.execute('UPDATE economy_inventories SET revision = %s WHERE character_id = %s',
                       (revision + 1, character))
            snapshots[character] = self._snapshot(db, character, revision + 1)
        return {'ok': True, 'inventories': snapshots}

    def _move_instance(self, db, sender, recipient, instance):
        revisions = self._lock_owners(db, [sender, recipient])
        slot = db.execute("""
            SELECT item_id FROM economy_inventory_slots WHERE character_id=%s AND instance_id=%s
        """, (sender[0],instance)).fetchone()
        if not slot:
            raise Rejected('instance_not_owned')
        rows = registered_rows(db,[slot['item_id']])
        if not rows or rows[0]['retired_at'] is not None or not rows[0]['tradeable']:
            raise Rejected('trade_forbidden')
        occupied = {row['slot'] for row in self._snapshot(db, recipient[0], revisions[recipient[0]])['items']}
        slot = next((i for i in range(1, self.capacity + 1) if i not in occupied), None)
        if slot is None:
            raise Rejected('inventory_full')
        db.execute('UPDATE economy_inventory_slots SET character_id = %s, slot = %s WHERE instance_id = %s',
                   (recipient[0], slot, instance))
        return self._finish(db, revisions)

    def _commit(self, db, changes, exchange, active_only=False, shop=False):
        ids = sorted({item for _, take, give in changes for item in {*take, *give}})
        definitions = {row['item_id']: row for row in registered_rows(db,ids)}
        if set(ids) != definitions.keys():
            raise Rejected('unknown_item')
        if any(row['kind'] == 'currency' for row in definitions.values()) and not self.currency_stack:
            raise Rejected('inventory_currency_authority_unavailable')
        if active_only and any(row['retired_at'] is not None for row in definitions.values()):
            raise Rejected('item_retired')
        if shop and any(not ownership(row) for row in definitions.values()):
            raise Rejected('shop_item_protected')
        if exchange and any(not self._stack(row) or not row['tradeable'] for row in definitions.values()):
            raise Rejected('trade_forbidden')
        revisions = self._lock_owners(db, [owner for owner, _, _ in changes])
        for (character, _), take, give in changes:
            rows = {row['slot']: row for row in self._snapshot(db, character, revisions[character])['items']}
            original = {slot: row.copy() for slot, row in rows.items()}
            guarded = frozenset()
            instance_cost = {item for item in take if not self._stack(definitions[item])} if shop else set()
            if instance_cost:
                if self.protection is None:
                    raise Rejected('equipment_protection_unavailable')
                state = self.protection(db, character)
                if not isinstance(state, (set, frozenset)) or len(state) > self.capacity:
                    raise Rejected('equipment_protection_unavailable')
                try:
                    guarded = frozenset(_uuid(instance) for instance in state)
                except ValueError as exc:
                    raise Rejected('equipment_protection_unavailable') from exc
            self._debit(rows, take, instance_cost, guarded)
            self._credit(rows, give, definitions, exchange)
            # Do not recreate unaffected slots (including equipped instances). Free removed slots
            # first, then insert/update only touched rows, under the same owner lock.
            for slot in sorted(original.keys() - rows.keys()):
                db.execute('DELETE FROM economy_inventory_slots WHERE character_id=%s AND slot=%s', (character, slot))
            for slot, row in sorted(rows.items()):
                if original.get(slot) == row:
                    continue
                db.execute("""
                    INSERT INTO economy_inventory_slots VALUES (%s,%s,%s,%s,%s)
                    ON CONFLICT (character_id,slot) DO UPDATE SET item_id=EXCLUDED.item_id,
                        quantity=EXCLUDED.quantity,instance_id=EXCLUDED.instance_id
                """, (character, slot, row['itemId'], row['quantity'], row['instanceId']))
        return self._finish(db, revisions)

    @staticmethod
    def _stack(row):
        return row['kind'] == 'material' or (row['kind'] == 'currency' and row['subtype'] == 'stack')

    @staticmethod
    def _debit(rows, take, instance_cost, guarded):
        for item, amount in take.items():
            if item in instance_cost:
                candidates = [slot for slot in sorted(rows)
                              if rows[slot]['itemId'] == item and rows[slot]['instanceId'] is not None]
                available = [slot for slot in candidates if rows[slot]['instanceId'] not in guarded]
                if len(available) < amount:
                    raise Rejected('owned_items_locked' if len(candidates) >= amount else 'insufficient_items')
                for slot in available[:amount]:
                    del rows[slot]
                continue
            for slot in sorted(rows):
                row = rows[slot]
                if row['itemId'] != item or row['instanceId'] is not None:
                    continue
                removed = min(amount, row['quantity'])
                row['quantity'] -= removed
                amount -= removed
                if not row['quantity']:
                    del rows[slot]
                if not amount:
                    break
            if amount:
                raise Rejected('insufficient_items')

    def _credit(self, rows, give, definitions, exchange):
        for item, amount in give.items():
            row = definitions[item]
            if row['retired_at'] is not None and not exchange:
                raise Rejected('item_retired')
            unique = not self._stack(row)
            limit = row['max_stack']
            if not unique:
                for slot in sorted(rows):
                    stack = rows[slot]
                    if stack['itemId'] == item and stack['instanceId'] is None:
                        added = min(amount, max(0, limit - stack['quantity']))
                        stack['quantity'] += added
                        amount -= added
                    if not amount:
                        break
            for slot in range(1, self.capacity + 1):
                if not amount:
                    break
                if slot not in rows:
                    added = min(amount, limit)
                    rows[slot] = {'slot': slot, 'itemId': item, 'quantity': added,
                                  'instanceId': str(uuid4()) if unique else None}
                    amount -= added
            if amount:
                raise Rejected('inventory_full')
