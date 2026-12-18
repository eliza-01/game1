"""Ron material budget: existing inventory and 009 receipt table in disposable PostgreSQL."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

import psycopg

from purchase_quest_postgres import owner, call, MATERIALS
from studio_economy_isolated import EconomyInventory, seed_catalog, temporary_postgres

HISTORY = ['greetings__newbie_axe', 'greetings__newbie_pickaxe']
BUDGET = [dict(row,quantity=2) for row in MATERIALS]
KEY = 'greetings__material_budget'
ONES = [{'itemId':row['itemId'],'amount':1} for row in MATERIALS]
TWOS = [{'itemId':row['itemId'],'amount':2} for row in MATERIALS]


def give(inv,actor,**kwargs):
    return call(inv,'budget',actor,**(dict(target=BUDGET,history=HISTORY)|kwargs))


def stock(inv,actor):
    return {r['itemId']:r['quantity'] for r in inv.snapshot(actor['characterId'],actor['accountId'])['items']}


def main():
    with temporary_postgres() as database, TemporaryDirectory(prefix='game1-material-budget-') as name:
        wood, axe = seed_catalog(Path(name), database)
        inv = EconomyInventory(database,30)
        fresh = owner()
        with ThreadPoolExecutor(max_workers=6) as pool:
            outcomes = list(pool.map(lambda _:give(inv,fresh)[1],range(12)))
        assert all(r['ok'] for r in outcomes)
        assert [r['deltas'] for r in outcomes if r['deltas']]==[TWOS]
        assert stock(inv,fresh)=={2:2,3:2,4:2}
        assert call(inv,'complete',fresh,questId=KEY)[1]['stage']=='complete'
        assert give(inv,fresh)[1]=={'ok':True,'stage':'complete','deltas':[]}
        assert call(inv,'accept',fresh,questId=HISTORY[1],materials=MATERIALS)[1]['error']=='quest_budget_active'
        assert give(inv,dict(fresh,accountId=99))[0]==403
        assert give(inv,fresh,shopId='wrong')[1]['error']=='quest_binding_changed'

        prior = owner()
        assert call(inv,'accept',prior,questId=HISTORY[0],materials=MATERIALS)[1]['granted']
        assert call(inv,'complete',prior,questId=HISTORY[0])[1]['stage']=='complete'
        assert inv.adjust(str(uuid4()),'fixture:spent',prior['characterId'],prior['accountId'],{2:1,4:1},{})['ok']
        assert stock(inv,prior)=={3:1}
        assert give(inv,prior)[1]['deltas']==ONES
        assert stock(inv,prior)=={2:1,3:2,4:1}
        assert not give(inv,prior)[1]['deltas']
        assert call(inv,'accept',prior,questId=HISTORY[1],materials=MATERIALS)[1]['error']=='quest_budget_active'

        race=owner()
        with ThreadPoolExecutor(max_workers=6) as pool:
            outcomes=list(pool.map(lambda i:give(inv,race)[1] if i%2 else
                                   call(inv,'accept',race,questId=HISTORY[0],materials=MATERIALS)[1],range(8)))
        assert stock(inv,race)=={2:2,3:2,4:2}
        assert all(r['ok'] or r['error']=='quest_budget_active' for r in outcomes)

        small=EconomyInventory(database,3)
        blocked=owner()
        assert small.adjust(str(uuid4()),'fixture:full',blocked['characterId'],blocked['accountId'],{},{wood:1})['ok']
        assert give(small,blocked)[1]['error']=='inventory_full'
        assert stock(small,blocked)=={wood:1}
        assert call(small,'complete',blocked,questId=KEY)[1]['error']=='quest_not_accepted'
        assert small.adjust(str(uuid4()),'fixture:space',blocked['characterId'],blocked['accountId'],{wood:1},{})['ok']
        assert give(small,blocked)[1]['deltas']==TWOS
        assert give(inv,owner(),target=[{'itemId':axe,'quantity':2}])[1]['error']=='quest_material_invalid'

        error=owner()
        with database.connect() as db:
            db.execute("ALTER TABLE economy_purchase_quests ADD CHECK (shop_id <> 'forced_budget_failure')")
        try:
            give(inv,error,shopId='forced_budget_failure')
        except psycopg.errors.CheckViolation:
            pass
        else:
            raise AssertionError('expected failed receipt')
        assert stock(inv,error)=={}
        assert call(inv,'complete',error,questId=KEY)[1]['error']=='quest_not_accepted'
        assert give(inv,error)[1]['deltas']==TWOS
    print('PASS: budget exact 2/2/2, existing completed kit minus spent inventory, concurrent old/new grants, no low-capacity writes, rollback, binding and owner')


if __name__ == '__main__':
    main()
