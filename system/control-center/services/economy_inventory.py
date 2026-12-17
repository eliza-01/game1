"""Durable inventory writes. Callers authorize the source before submitting."""
import hashlib
import json
import re
from uuid import NAMESPACE_URL, UUID, uuid4, uuid5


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
    def __init__(self, database, capacity):
        if type(capacity) is not int or not 1 <= capacity <= 1000:
            raise ValueError('invalid capacity')
        self.database = database
        self.capacity = capacity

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
        owner = _owner(character, account)
        debits, credits = _amounts(take), _amounts(give)
        if not (debits or credits):
            raise ValueError('empty operation')
        return self._apply(operation_id, source, [(owner, debits, credits)], False)

    def exchange(self, operation_id, source, first, second, first_offer, second_offer):
        first, second = _owner(*first), _owner(*second)
        sent, received = _amounts(first_offer), _amounts(second_offer)
        if first[0] == second[0] or not (sent or received):
            raise ValueError('invalid exchange')
        return self._apply(operation_id, source,
                           [(first, sent, received), (second, received, sent)], True)

    def _apply(self, operation_id, source, changes, exchange):
        changes = sorted(changes)
        return self._record(operation_id, source, {'changes': changes, 'exchange': exchange},
                            [owner[0] for owner, _, _ in changes],
                            lambda db: self._commit(db, changes, exchange))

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
        row = db.execute("""
            SELECT i.tradeable FROM economy_inventory_slots s
            JOIN economy_published_items i USING (item_id)
            WHERE s.character_id = %s AND s.instance_id = %s
        """, (sender[0], instance)).fetchone()
        if not row:
            raise Rejected('instance_not_owned')
        if not row['tradeable']:
            raise Rejected('trade_forbidden')
        occupied = {row['slot'] for row in self._snapshot(db, recipient[0], revisions[recipient[0]])['items']}
        slot = next((i for i in range(1, self.capacity + 1) if i not in occupied), None)
        if slot is None:
            raise Rejected('inventory_full')
        db.execute('UPDATE economy_inventory_slots SET character_id = %s, slot = %s WHERE instance_id = %s',
                   (recipient[0], slot, instance))
        return self._finish(db, revisions)

    def _commit(self, db, changes, exchange):
        ids = sorted({item for _, take, give in changes for item in {*take, *give}})
        definitions = {row['item_id']: row for row in db.execute(
            'SELECT item_id, kind, max_stack, tradeable, retired_at FROM economy_published_items WHERE item_id = ANY(%s)',
            (ids,))}
        if set(ids) != definitions.keys():
            raise Rejected('unknown_item')
        if exchange and any(row['kind'] != 'material'
                            or not row['tradeable']
                            for row in definitions.values()):
            raise Rejected('trade_forbidden')
        revisions = self._lock_owners(db, [owner for owner, _, _ in changes])
        for (character, _), take, give in changes:
            rows = {row['slot']: row for row in self._snapshot(db, character, revisions[character])['items']}
            self._debit(rows, take)
            self._credit(rows, give, definitions, exchange)
            db.execute('DELETE FROM economy_inventory_slots WHERE character_id = %s', (character,))
            for row in rows.values():
                db.execute('INSERT INTO economy_inventory_slots VALUES (%s, %s, %s, %s, %s)',
                           (character, row['slot'], row['itemId'], row['quantity'], row['instanceId']))
        return self._finish(db, revisions)

    @staticmethod
    def _debit(rows, take):
        for item, amount in take.items():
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
            unique = row['kind'] != 'material'
            limit = row['max_stack']
            if not unique:
                for slot in sorted(rows):
                    stack = rows[slot]
                    if stack['itemId'] == item:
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
