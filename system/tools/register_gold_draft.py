"""Register the exact local wallet template and its text, not its balance."""
import argparse
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import sys
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from localization.catalog import read_catalog, render_luau, validate_catalog
from localization.postgres_catalog import LocalizationCatalog
from services.economy_catalog import EconomyCatalog
from services import item_catalog
from services.gameplay_icon_library import DEFAULTS as ICONS

NAME = 'items.gold'
TEXT = {'source': 'Золото', 'translations': {
    'ru-ru': 'Золото', 'en-us': 'Gold', 'de-de': 'Gold', 'zh-cn': '金币',
    'it-it': 'Oro', 'es-es': 'Oro', 'fr-fr': 'Or', 'pt-br': 'Ouro',
    'ja-jp': 'ゴールド', 'ko-kr': '골드',
}}
MIGRATION = '008_wallet_currency_catalog.sql'
TEMPLATE = dict(slug='gold', name=TEXT['translations']['en-us'],
                description='Wallet currency reference. Not an inventory stack or payment method.',
                kind='currency', subtype='wallet', iconKey='Coins', weightGrams=0,
                referencePrice=0, maxStack=1, permissions=dict.fromkeys(item_catalog.FLAGS, False))


def register(catalog, locale_store, apply_plan=None, backup=None):
    if (apply_plan is None) != (backup is None):
        raise ValueError('Apply requires the reviewed plan and a new backup path')
    with catalog.lock, catalog.database.connect() as db:
        if apply_plan is None:
            db.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY')
        else:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
        state = catalog._state(db, lock=apply_plan is not None)
        if not state['initialized'] or ICONS.get('Coins') != 'badge.coins':
            raise ValueError('The economy catalog or its wallet icon is unavailable')
        candidates = db.execute(
            "SELECT item_id, slug, sku, draft_revision, published_revision, retired_at FROM economy_items "
            "WHERE slug IN ('gold', 'coins', 'coin', 'gold_coin') OR sku LIKE 'CUR-%' ORDER BY item_id"
        ).fetchall()
        if len(candidates) > 1 or candidates and candidates[0]['slug'] != 'gold':
            raise ValueError('Another currency identity exists; no write')
        existing = candidates[0] if candidates else None
        if existing and (existing['retired_at'] or existing['published_revision']
                         or not existing['draft_revision']
                         or catalog._definition(db, existing['item_id'], existing['draft_revision']) != TEMPLATE):
            raise ValueError('Existing gold registration differs; no write')
        local = locale_store._snapshot(db)
        localized = local['groups']['items'].get(NAME)
        if localized is not None and localized != TEXT:
            raise ValueError('Existing wallet translation differs; no write')
        versions = [r['name'] for r in db.execute('SELECT name FROM economy_schema_versions ORDER BY name')]
        prior = sorted(p.name for p in catalog.database.migrations.glob('00[1-7]_*.sql'))
        if versions not in (prior, [*prior, MIGRATION]):
            raise ValueError('Unexpected economy schema; no write')
        if localized is None:
            prospective = deepcopy(local)
            prospective['groups']['items'][NAME] = TEXT
            validate_catalog(prospective)
        plan = dict(revision=state['revision'], existing=existing, register=existing is None,
                    addTranslation=localized is None, migration=MIGRATION if MIGRATION not in versions else None)
        digest = hashlib.sha256(json.dumps([plan, TEMPLATE, TEXT], sort_keys=True, default=str).encode()).hexdigest()
        plan['fingerprint'] = digest
        if apply_plan is None:
            return plan
        if apply_plan != digest:
            raise ValueError('Reviewed preview no longer matches; no write')
        if existing and localized is not None and not plan['migration']:
            return dict(plan, itemId=existing['item_id'], finalRevision=state['revision'])
        with Path(backup).open('x', encoding='utf-8') as out:
            json.dump(dict(plan=plan, localization=localized, migrations=versions), out, default=str, indent=2)
        if plan['migration']:
            db.execute('SELECT pg_advisory_xact_lock(1748021)')
            if not db.execute('SELECT 1 FROM economy_schema_versions WHERE name = %s', (MIGRATION,)).fetchone():
                db.execute((catalog.database.migrations / MIGRATION).read_text(encoding='utf-8'))
                db.execute('INSERT INTO economy_schema_versions VALUES (%s)', (MIGRATION,))
        if existing is None:
            item = item_catalog.normalize(TEMPLATE)
            item_id = catalog._register(db, item)
            catalog._write_draft(db, item_id, item)
            db.execute('UPDATE economy_catalog_state SET revision = revision + 1 WHERE singleton')
        else:
            item_id = existing['item_id']
        if localized is None:
            locale_store._insert_text(db, 'items', {NAME: TEXT})
        return dict(plan, itemId=item_id, finalRevision=state['revision'] + (existing is None))


def project_localization(store):
    """Update projection only if its one missing row is exactly items.gold."""
    with store.database.connect() as db:
        db.execute('SELECT pg_advisory_xact_lock(1748022)')
        current = store._snapshot(db)
        before = deepcopy(current)
        if before['groups']['items'].pop(NAME, None) != TEXT:
            raise ValueError('Expected gold localization entry was not registered')
        authored = read_catalog(store.root)
        runtime = (store.root / 'src/shared/localization/GameTextCatalog.luau').read_text(encoding='utf-8')
        if authored == current and runtime == render_luau(current):
            return 'current'
        if authored != before or runtime != render_luau(before):
            raise ValueError('Unrelated localization projection differs; no files written')
        store._write_projection(current)
        return 'items.gold projected'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply-plan')
    parser.add_argument('--backup', type=Path)
    parser.add_argument('--project-localization', action='store_true')
    args = parser.parse_args()
    store = LocalizationCatalog(ROOT)
    if args.project_localization:
        if args.apply_plan or args.backup:
            parser.error('Projection is a separate verification step')
        print(project_localization(store))
        return
    catalog = EconomyCatalog(ROOT, SimpleNamespace())
    print(json.dumps(register(catalog, store, args.apply_plan, args.backup), default=str, indent=2))


if __name__ == '__main__':
    main()
