"""Model-only authoring and live balance preview against disposable PostgreSQL."""
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch
from urllib.parse import urlparse

from studio_economy_isolated import ROOT, seed_catalog, temporary_postgres
from api import items as item_api
from services import game_balance
from services.economy_catalog import EconomyCatalog
from services.item_catalog import ItemCatalog, MANIFEST, RUNTIME


def model(slug, kind='sword', **overrides):
    return dict(dict(slug=slug, weapon_type=kind, model_asset_id='123',
                     model_sha256='fixture', model_published_sha256='fixture',
                     moderation_state='Approved'), **overrides)


def by_id(snapshot, id_):
    return next(row for row in snapshot['items'] if row['id'] == id_)


def test_fixture(database, work):
    wood_id, axe_id = seed_catalog(work, database)
    choices = [
        model('newbie_axe', 'axe'),
        model('fixture_hammer'),
        model('fixture_sabre'),
        model('fixture_bow', 'bow'),
        model('fixture_pending', moderation_state='Reviewing'),
        model('fixture_changed', model_published_sha256='stale'),
        model('fixture_fake_id', model_asset_id='0'),
    ]
    catalog = EconomyCatalog(work, SimpleNamespace(list=lambda: choices))
    catalog.database = database
    projection = ItemCatalog(work)
    deps = {'items': catalog}
    config = work / 'config/balance/gameplay.json'
    balance_bytes = config.read_bytes()

    def read():
        code, result = item_api.read(urlparse('/api/items'), deps)
        assert code == 200, result
        return result

    def send(payload, path='/api/items/model'):
        return item_api.write(path, lambda: payload, deps)

    def bind(rev, id_, slug, **extra):
        return send(dict(revision=rev, id=id_, modelSlug=slug, **extra))

    start = read()
    assert start['options']['assignableModels'] == sorted((
        'newbie_axe', 'fixture_hammer', 'fixture_sabre', 'fixture_bow',
    ))
    existing = by_id(start, axe_id)
    assert existing['modelSlug'] == 'newbie_axe' and existing['balanceId'] == 'weapon_035'
    code, approved = send(dict(revision=start['revision'], id=axe_id), '/api/items/publish')
    assert code == 200 and by_id(approved, axe_id)['publishedModelSlug'] == 'newbie_axe'
    published_version = by_id(approved, axe_id)['publishedRevision']
    template = by_id(projection.load(), axe_id)
    item = {key: value for key, value in template.items() if key not in ('id', 'sku', 'retired')}
    item.update(description='Keep draft description', referencePrice=93, weightGrams=114)
    code, edited = send(dict(revision=approved['revision'], id=axe_id, item=item), '/api/items')
    assert code == 200
    before = by_id(edited, axe_id)

    bad_payloads = [
        (axe_id, '', {}, 'modelSlug'),
        (axe_id, 'fixture_hammer ', {}, 'slug'),
        (axe_id, 'fixture_pending', {}, 'approved'),
        (axe_id, 'fixture_changed', {}, 'approved'),
        (axe_id, 'fixture_fake_id', {}, 'approved'),
        (axe_id, 'missing_model', {}, 'approved'),
        (axe_id, 'fixture_hammer', {'balanceId': 'weapon_001'}, 'Invalid catalog operation'),
        (wood_id, 'fixture_hammer', {}, 'Only weapons and tools'),
        (2147483647, 'fixture_hammer', {}, 'Unknown or retired'),
    ]
    original_runtime = (work / RUNTIME).read_bytes()
    for id_, slug, extra, reason in bad_payloads:
        code, result = bind(edited['revision'], id_, slug, **extra)
        assert code == 400 and reason in result['error'], (id_, slug, code, result)
    assert read()['revision'] == edited['revision']
    assert (work / RUNTIME).read_bytes() == original_runtime

    code, linked = bind(edited['revision'], axe_id, 'fixture_hammer')
    assert code == 200 and linked['revision'] == edited['revision'] + 1 and linked['savedId'] == axe_id
    assert linked['exportWarning'] is None and linked['options']['runtimeProjectionReady']
    after = by_id(linked, axe_id)
    assert after == dict(before, modelSlug='fixture_hammer', draftRevision=after['draftRevision'])
    assert after['draftRevision'] == before['draftRevision'] + 1
    assert after['publishedRevision'] == published_version and after['publishedModelSlug'] == 'newbie_axe'
    assert after['balanceId'] == 'weapon_035' and after['balance']['type'] == 'axe'
    assert linked['options']['modelTypes']['fixture_hammer'] == 'sword'
    assert by_id(projection.load(), axe_id) == dict(template, **dict(
        item, modelSlug='fixture_hammer'))
    assert by_id(projection.load(), wood_id)['slug'] == 'wood'
    catalog.verify()
    with database.connect() as db:
        history = db.execute(
            'SELECT revision, model_slug FROM economy_equipment_revisions WHERE item_id=%s ORDER BY revision',
            (axe_id,),
        ).fetchall()
        assert next(row for row in history if row['revision'] == published_version)['model_slug'] == 'newbie_axe'
        assert history[-1]['model_slug'] == 'fixture_hammer'

    # Stale CAS fails even when the stale request happens to target the current model.
    assert bind(edited['revision'], axe_id, 'fixture_hammer')[0] == 409
    assert bind(edited['revision'], axe_id, 'fixture_sabre')[0] == 409
    code, noop = bind(linked['revision'], axe_id, 'fixture_hammer')
    assert code == 200 and noop['revision'] == linked['revision']
    assert by_id(noop, axe_id) == after
    assert config.read_bytes() == balance_bytes
    assert not (work / MANIFEST).with_suffix('.bak').exists()

    # Export failure is not a failed SQL commit. A retry of that exact now-current
    # binding refreshes only the interrupted projection, not the item revision.
    with patch.object(catalog, 'export', side_effect=OSError('fixture export blocked')):
        code, pending = bind(linked['revision'], axe_id, 'fixture_sabre')
    assert code == 200 and pending['exportWarning'] and pending['revision'] == linked['revision'] + 1
    assert not pending['options']['runtimeProjectionReady']
    assert by_id(projection.load(), axe_id)['modelSlug'] == 'fixture_hammer'
    code, resumed = bind(pending['revision'], axe_id, 'fixture_sabre')
    assert code == 200 and resumed['revision'] == pending['revision']
    assert not resumed['exportWarning'] and resumed['options']['runtimeProjectionReady']
    assert by_id(projection.load(), axe_id)['modelSlug'] == 'fixture_sabre'
    catalog.verify()

    # Two editors with one shared revision cannot silently replace each other's asset.
    with ThreadPoolExecutor(max_workers=2) as pool:
        contenders = [pool.submit(bind, resumed['revision'], axe_id, slug)
                      for slug in ('fixture_hammer', 'fixture_bow')]
        results = [future.result() for future in contenders]
    assert sorted(code for code, _ in results) == [200, 409]
    winner = next(response for code, response in results if code == 200)
    assert by_id(read(), axe_id) == by_id(winner, axe_id)

    # A model-only edit does not force the author to invent a gameplay profile.
    shovel = next(row for row in read()['items'] if row['slug'] == 'newbie_shovel')
    code, with_shovel = bind(winner['revision'], shovel['id'], 'fixture_hammer')
    assert code == 200 and by_id(with_shovel, shovel['id'])['balanceId'] == ''
    code, retired = send(dict(revision=with_shovel['revision'], id=shovel['id']), '/api/items/retire')
    assert code == 200
    assert bind(retired['revision'], shovel['id'], 'fixture_bow')[0] == 400

    # Database → Weapons saves the canonical profile JSON, not the SQL mirror.
    # Item preview tracks that change immediately without changing item valuation.
    with database.connect() as db:
        old_sql = db.execute("SELECT price,damage FROM economy_weapon_balance_revisions "
                             "WHERE balance_id='weapon_035'").fetchone()
    assert old_sql is not None
    profiles = json.loads(balance_bytes)
    row = next(r for r in profiles['weapons'] if r['id'] == 'weapon_035')
    row['damage'] += 37
    row['price'] += 91
    registry = work / 'src/shared/balance/BalanceRegistry.luau'
    registry.parent.mkdir(parents=True)
    copyfile(ROOT / 'src/shared/balance/BalanceRegistry.luau', registry)
    refs = [{'slug': slug} for slug in profiles['weaponBindings']]
    with patch.object(game_balance, 'SOURCE', config), patch.object(game_balance, 'OUTPUT', registry):
        game_balance.save(profiles, game_balance.digest(json.loads(balance_bytes)), refs, [])
        assert game_balance.load() == profiles
    refreshed = by_id(read(), axe_id)
    assert refreshed['balance']['price'] == old_sql['price'] + 91
    assert refreshed['balance']['damage'] == old_sql['damage'] + 37
    assert refreshed['referencePrice'] == 93
    with database.connect() as db:
        assert old_sql == db.execute("SELECT price,damage FROM economy_weapon_balance_revisions "
                                     "WHERE balance_id='weapon_035'").fetchone()
    catalog.verify()


def main():
    with temporary_postgres() as database, TemporaryDirectory(prefix='game1-item-model-fixture-') as name:
        test_fixture(database, Path(name))
    print('PASS: item model-only API, revision CAS, preserved approvals, recovery/export, live balance preview')


if __name__ == '__main__':
    main()
