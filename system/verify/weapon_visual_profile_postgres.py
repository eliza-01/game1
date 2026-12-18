"""Independent visual and canonical profile links on disposable PostgreSQL."""
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from studio_economy_isolated import seed_catalog, temporary_postgres
from services.economy_catalog import EconomyCatalog
from services.item_catalog import ItemCatalog


def main():
    with temporary_postgres() as database, TemporaryDirectory(prefix='game1-visual-profile-test-') as name:
        work = Path(name)
        seed_catalog(work, database)
        fixture = dict(slug='fixture_hammer', weapon_type='sword', model_asset_id='123',
                       model_sha256='fixture', model_published_sha256='fixture', moderation_state='Approved')
        catalog = EconomyCatalog(work, SimpleNamespace(list=lambda:[fixture]))
        catalog.database = database
        axe = next(row for row in ItemCatalog(work).load()['items'] if row['slug']=='newbie_axe')
        definition = {key: value for key, value in axe.items() if key != 'id'}
        definition.update(slug='fixture_pickaxe', modelSlug='fixture_hammer', balanceId='weapon_035')
        draft = catalog.save(dict(revision=catalog.snapshot()['revision'],id=None,item=definition))
        id_ = draft['savedId']
        view = next(row for row in draft['items'] if row['id']==id_)
        assert view['modelSlug']=='fixture_hammer' and view['balanceId']=='weapon_035'
        assert view['balance']['type']=='axe' and draft['options']['modelTypes']['fixture_hammer']=='sword'
        assert draft['options']['profileTypes']['weapon_035']=='axe' and not view['publishedRevision']
        for phase in ('draft','published'):
            catalog.initialize()
            with database.connect() as db:
                rows = db.execute("SELECT item_id FROM economy_weapon_balance_revisions WHERE balance_id='weapon_035'").fetchall()
                assert rows == [{'item_id':axe['id']}], rows
            if phase=='draft':
                state = catalog.publish(dict(revision=draft['revision'],id=id_))
                assert not state['exportWarning']
        catalog.verify()
        projection = ItemCatalog(work).load()
        exported = next(row for row in projection['items'] if row['id']==id_)
        assert exported['modelSlug']=='fixture_hammer' and exported['balanceId']=='weapon_035'
        assert next(row for row in projection['items'] if row['id']==axe['id'])==axe
        for field,bad,reason in [('modelSlug','missing','approved'),('balanceId','weapon_missing','existing balance profile')]:
            state = catalog.save(dict(revision=state['revision'],id=id_,item=dict(definition,**{field:bad})))
            try: catalog.publish(dict(revision=state['revision'],id=id_))
            except ValueError as exc: assert reason in str(exc)
            else: raise AssertionError('Invalid technical reference accepted')
            assert next(row for row in ItemCatalog(work).load()['items'] if row['id']==id_)==exported
    print('PASS: shared profile with independent visual saves, reads and exports; canonical axe profile retained; technical failures rejected.')


if __name__ == '__main__':
    main()
