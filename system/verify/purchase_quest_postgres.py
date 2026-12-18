"""Purchase quest and exact-item grants on a separately provisioned PostgreSQL."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

import psycopg

from studio_economy_isolated import EconomyInventory, PREFIX, dispatch, seed_catalog, temporary_postgres


def owner(account=12):
    return {'characterId': str(uuid4()), 'accountId': account}


def context(actor):
    return {'owner': actor, 'questId': 'greetings', 'shopId': 'village_blacksmith',
            'targetNpcId': 'npc_6de4624d878b4e7b9e7a4d77406b071b'}


def call(inv, verb, actor, **extra):
    return dispatch(PREFIX + 'purchase-quest-' + verb, dict(context(actor), **extra), inv)


MATERIALS = [{'itemId': item, 'quantity': 1} for item in (2, 3, 4)]


def main():
    with temporary_postgres() as database, TemporaryDirectory(prefix='game1-purchase-quest-') as scratch:
        wood, axe = seed_catalog(Path(scratch), database)
        inv = EconomyInventory(database, 30)
        ids = lambda actor: [(r['itemId'], r['quantity']) for r in inv.snapshot(actor['characterId'], actor['accountId'])['items']]
        actor = owner()
        assert call(inv, 'complete', actor)[1]['error'] == 'quest_not_accepted'
        with ThreadPoolExecutor(max_workers=6) as pool:
            outcomes = list(pool.map(lambda _: call(inv, 'accept', actor, materials=MATERIALS)[1], range(12)))
        assert all(r['ok'] and r['stage'] == 'accepted' for r in outcomes)
        assert sum(r['granted'] for r in outcomes) == 1
        assert ids(actor) == [(2, 1), (3, 1), (4, 1)]
        assert call(inv, 'complete', actor, shopId='other')[1]['error'] == 'quest_binding_changed'
        assert call(inv, 'complete', actor, targetNpcId='npc_wrong')[1]['error'] == 'quest_binding_changed'
        assert call(inv, 'complete', dict(actor, accountId=99))[0] == 403
        assert call(inv, 'accept', dict(actor, accountId=99), materials=MATERIALS)[0] == 403
        with ThreadPoolExecutor(max_workers=6) as pool:
            completions = list(pool.map(lambda _: call(inv, 'complete', actor)[1], range(12)))
        assert all(r['ok'] and r['stage'] == 'complete' for r in completions)
        assert sum(r['changed'] for r in completions) == 1
        reopened = EconomyInventory(database, 30)
        assert call(reopened, 'accept', actor, materials=MATERIALS)[1] == {
            'ok': True, 'stage': 'complete', 'granted': False, 'changed': False}
        # Different tool keys share one quest identity and one owner, not one
        # reward receipt. Reopening or re-accepting must never re-grant the axe.
        staged = owner()
        axe_key, pick_key = 'greetings__newbie_axe', 'greetings__newbie_pickaxe'
        assert call(inv,'accept',staged,questId=axe_key,materials=MATERIALS)[1]['granted']
        assert call(inv,'complete',staged,questId=axe_key)[1]['stage']=='complete'
        assert call(inv,'complete',staged,questId=pick_key)[1]['error']=='quest_not_accepted'
        assert not call(reopened,'accept',staged,questId=axe_key,materials=MATERIALS)[1]['granted']
        pick_up = [{'itemId':2,'quantity':2},{'itemId':4,'quantity':1}]
        assert call(reopened,'accept',staged,questId=pick_key,materials=pick_up)[1]['granted']
        assert ids(staged)==[(2,3),(3,1),(4,2)]
        assert not call(inv,'accept',staged,questId=pick_key,materials=pick_up)[1]['granted']
        assert call(inv,'complete',staged,questId=pick_key)[1]['stage']=='complete'
        # Capacity rejection must not become a terminal or partial acceptance.
        full = owner()
        small = EconomyInventory(database, 3)
        assert small.adjust(str(uuid4()), 'test:setup', full['characterId'], full['accountId'], {}, {wood: 1})['ok']
        assert call(small, 'accept', full, materials=MATERIALS)[1]['error'] == 'inventory_full'
        assert ids(full) == [(wood, 1)]
        assert call(small, 'complete', full)[1]['error'] == 'quest_not_accepted'
        assert small.adjust(str(uuid4()), 'test:setup', full['characterId'], full['accountId'], {wood: 1}, {})['ok']
        assert call(small, 'accept', full, materials=MATERIALS)[1]['granted']
        assert ids(full) == [(2, 1), (3, 1), (4, 1)]
        no_gear = owner()
        assert call(inv, 'accept', no_gear, materials=[{'itemId': axe, 'quantity': 1}])[1]['error'] == 'quest_material_invalid'
        assert ids(no_gear) == []
        # Fail after the inventory SQL succeeded but before the quest row can be
        # inserted. This must roll back *both* regardless of transport outcome.
        rollback = owner()
        with database.connect() as db:
            db.execute("ALTER TABLE economy_purchase_quests ADD CHECK (quest_id <> 'forced_rollback')")
        try:
            call(inv, 'accept', rollback, questId='forced_rollback', materials=MATERIALS)
        except psycopg.errors.CheckViolation:
            pass
        else:
            raise AssertionError('Expected injected write failure')
        assert ids(rollback) == []
        assert call(inv, 'complete', rollback, questId='forced_rollback')[1]['error'] == 'quest_not_accepted'
    print('PASS: isolated PostgreSQL, concurrent accept/complete, independent tools, wrong owner/shop/NPC, reconnect replay, full bag retry, forced atomic rollback')


if __name__ == '__main__':
    main()
