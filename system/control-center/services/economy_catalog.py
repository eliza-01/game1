"""Published item catalog and editorial revisions backed by PostgreSQL."""
import json
from pathlib import Path
from threading import RLock

from . import item_catalog as templates
from .economy_postgres import EconomyDatabase
from .sound_timelines import atomic_text


class EconomyCatalog:
    def __init__(self, root, weapons):
        self.root = Path(root)
        self.database = EconomyDatabase(self.root)
        self.weapons = weapons
        self.lock = RLock()

    def initialize(self):
        self.database.migrate()
        with self.database.connect() as db:
            state = self._state(db, lock=True)
            if not state['initialized']:
                seed = templates.ItemCatalog(self.root).load()
                for item in seed['items']:
                    definition = dict(item)
                    item_id = definition.pop('id')
                    sku = self._allocate_sku(db, item['kind'])
                    db.execute('INSERT INTO economy_items (item_id, slug, sku) VALUES (%s, %s, %s)',
                               (item_id, item['slug'], sku))
                    self._append(db, item_id, definition, 1)
                    db.execute('UPDATE economy_items SET published_revision = 1 WHERE item_id = %s',
                               (item_id,))
                db.execute("""
                    SELECT setval(pg_get_serial_sequence('economy_items', 'item_id'),
                                  COALESCE(max(item_id), 1), count(*) > 0) FROM economy_items
                """)
                db.execute('UPDATE economy_catalog_state SET initialized = true, revision = %s',
                           (seed['revision'],))
            self._sync_weapon_balances(db)
        self.export()

    def _sync_weapon_balances(self, db):
        """Import every authored Database/Main weapon field into typed DB tables.

        This is deliberately separate from item identity and from grade.  The
        gameplay source remains unchanged; atk+0/max is still derived by the
        existing balance rules and is not copied or recalculated here.
        """
        source = json.loads((self.root / 'config/balance/gameplay.json').read_text(encoding='utf-8'))
        weapons = {row['id']: row for row in source.get('weapons', [])}
        rows = db.execute("""
            SELECT e.item_id, e.revision, e.balance_id
            FROM economy_equipment_revisions e
            JOIN economy_items i USING (item_id)
            WHERE (e.kind = 'weapon' OR e.balance_id = 'weapon_035')
              AND e.revision = COALESCE(i.draft_revision, i.published_revision)
        """).fetchall()
        for link in rows:
            row = weapons.get(link['balance_id'])
            if not row:
                continue
            recipe = row.get('recipe') or {}
            grade_code, required = self._grade(row['level'])
            db.execute("""
                INSERT INTO economy_weapon_balance_revisions
                    (item_id, revision, balance_id, level, weapon_type, rarity,
                     damage, price, attack_speed_delta, radius, arc, upgrade_price,
                     crit_chance, gathering_power, recipe_sword_balance_id,
                     recipe_quantity, recipe_fee)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                ON CONFLICT (item_id, revision) DO UPDATE SET
                    balance_id=excluded.balance_id, level=excluded.level,
                    weapon_type=excluded.weapon_type, rarity=excluded.rarity,
                    damage=excluded.damage, price=excluded.price,
                    attack_speed_delta=excluded.attack_speed_delta, radius=excluded.radius,
                    arc=excluded.arc, upgrade_price=excluded.upgrade_price,
                    crit_chance=excluded.crit_chance, gathering_power=excluded.gathering_power,
                    recipe_sword_balance_id=excluded.recipe_sword_balance_id,
                    recipe_quantity=excluded.recipe_quantity, recipe_fee=excluded.recipe_fee
            """, (link['item_id'], link['revision'], row['id'], row['level'], row['type'],
                   row['rarity'], row['damage'], row['price'], row['attackSpeedDelta'],
                   row['radius'], row['arc'], row['upgradePrice'], row['critChance'],
                   row.get('gatheringPower'), recipe.get('swordId'), recipe.get('quantity'),
                   recipe.get('fee')))
            db.execute("""
                INSERT INTO economy_weapon_grade_revisions (item_id, revision, grade_code, required_level)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (item_id, revision) DO UPDATE
                  SET grade_code=excluded.grade_code, required_level=excluded.required_level
            """, (link['item_id'], link['revision'], grade_code, required))

    @staticmethod
    def _grade(level):
        names = ('Newbie', 'D', 'C', 'B', 'A', 'S', 'SS', 'SSS')
        band = max(0, min(7, level // 10))
        return names[band] + ('+' if level % 10 >= 5 else ''), max(1, band * 10)

    @staticmethod
    def _state(db, lock=False):
        sql = 'SELECT revision, initialized FROM economy_catalog_state WHERE singleton'
        return db.execute(sql + (' FOR UPDATE' if lock else '')).fetchone()

    @staticmethod
    def _append(db, item_id, item, revision):
        db.execute("""
            INSERT INTO economy_item_revisions
                (item_id, revision, kind, subtype, name, description, icon_key, weight_grams,
                 reference_price, max_stack, tradeable, droppable, destroyable, sellable, depositable)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        """, (item_id, revision, item['kind'], item['subtype'], item['name'], item['description'],
              item['iconKey'], item['weightGrams'], item['referencePrice'], item['maxStack'],
              *(item['permissions'][flag] for flag in templates.FLAGS)))
        if item['kind'] != 'material':
            db.execute('INSERT INTO economy_equipment_revisions VALUES (%s, %s, %s, %s, %s)',
                       (item_id, revision, item['kind'], item['modelSlug'], item['balanceId']))

    @staticmethod
    def _item(row):
        item = {key: row[key] for key in ('slug', 'kind', 'subtype', 'name', 'description')}
        item.update(iconKey=row['icon_key'], weightGrams=row['weight_grams'],
                    referencePrice=row['reference_price'], maxStack=row['max_stack'],
                    permissions={key: row[key] for key in templates.FLAGS})
        if item['kind'] != 'material':
            item.update(modelSlug=row['model_slug'], balanceId=row['balance_id'])
        return item

    @staticmethod
    def _allocate_sku(db, kind):
        prefix = {'material': 'MAT', 'weapon': 'WPN', 'tool': 'TOOL'}[kind]
        row = db.execute("""
            INSERT INTO economy_item_sku_counters VALUES (%s, 1)
            ON CONFLICT (kind) DO UPDATE
            SET last_number = economy_item_sku_counters.last_number + 1
            RETURNING last_number
        """, (kind,)).fetchone()
        return f"{prefix}-{row['last_number']:06d}"

    def _references(self):
        balance = json.loads((self.root / 'config/balance/gameplay.json').read_text(encoding='utf-8'))
        profiles = {row['id']: row['type'] for row in balance['weapons']}
        models = {row['slug']: row for row in self.weapons.list()}
        return models, profiles

    @staticmethod
    def _check_assets(item, models, profiles):
        if item['kind'] == 'material':
            return
        model = models.get(item['modelSlug'])
        if (not model or not str(model.get('model_asset_id') or '').isdigit()
                or not model.get('model_sha256')
                or model['model_sha256'] != model.get('model_published_sha256')
                or model.get('moderation_state') != 'Approved'):
            raise ValueError('Select a current approved weapon or tool model')
        model_type = model['weapon_type']
        if item['kind'] == 'weapon' and not item['balanceId']:
            raise ValueError('Weapons require a balance profile')
        if item['balanceId'] and profiles.get(item['balanceId']) != model_type:
            raise ValueError('Model and balance profile must use the same weapon type')

    def snapshot(self):
        with self.database.connect() as db:
            state = self._state(db, lock=True)
            if not state['initialized']:
                raise RuntimeError('Economy catalog has not been initialized')
            rows = db.execute("""
                SELECT r.*, i.sku, i.draft_revision, i.published_revision, i.retired_at,
                       wb.balance_id AS balance_id, wb.level AS balance_level,
                       wb.weapon_type AS balance_weapon_type, wb.rarity AS balance_rarity,
                       wb.damage AS balance_damage, wb.price AS balance_price,
                       wb.attack_speed_delta, wb.radius AS balance_radius,
                       wb.arc AS balance_arc, wb.upgrade_price,
                       wb.crit_chance, wb.gathering_power,
                       wb.recipe_sword_balance_id, wb.recipe_quantity, wb.recipe_fee,
                       wg.grade_code, wg.required_level AS grade_required_level,
                       published.model_slug AS published_model_slug
                FROM economy_items i JOIN economy_catalog_revisions r
                ON (r.item_id, r.revision) =
                    (i.item_id, COALESCE(i.draft_revision, i.published_revision))
                LEFT JOIN economy_weapon_balance_revisions wb
                  ON (wb.item_id, wb.revision) = (r.item_id, r.revision)
                LEFT JOIN economy_weapon_grade_revisions wg
                  ON (wg.item_id, wg.revision) = (r.item_id, r.revision)
                LEFT JOIN economy_equipment_revisions published ON (published.item_id, published.revision)
                    = (i.item_id, i.published_revision)
                ORDER BY i.item_id
            """).fetchall()
        models, profiles = self._references()
        return {
            'revision': state['revision'],
            'items': [dict(self._item(row), id=row['item_id'], sku=row['sku'],
                           balance=(dict(id=row['balance_id'], level=row['balance_level'],
                                         type=row['balance_weapon_type'], rarity=row['balance_rarity'],
                                         damage=row['balance_damage'], price=row['balance_price'],
                                         attackSpeedDelta=row['attack_speed_delta'], radius=row['balance_radius'],
                                         arc=row['balance_arc'], upgradePrice=row['upgrade_price'],
                                         critChance=row['crit_chance'], gatheringPower=row['gathering_power'],
                                         recipe=(dict(swordId=row['recipe_sword_balance_id'], quantity=row['recipe_quantity'], fee=row['recipe_fee'])
                                                 if row['recipe_sword_balance_id'] else None),
                                         grade=dict(code=row['grade_code'], requiredLevel=row['grade_required_level']))
                                    if row['balance_id'] else None),
                           draftRevision=row['draft_revision'],
                           publishedRevision=row['published_revision'],
                           publishedModelSlug=row['published_model_slug'],
                           retired=row['retired_at'] is not None) for row in rows],
            'options': {'kinds': templates.KINDS, 'subtypes': templates.SUBTYPES,
                        'iconKeys': templates.ICON_KEYS, 'permissions': templates.FLAGS,
                        'models': sorted(models), 'profiles': sorted(profiles)},
        }

    def save(self, payload):
        return self._mutate(payload, 'draft')

    def publish(self, payload):
        return self._mutate(payload, 'publish')

    def retire(self, payload):
        return self._mutate(payload, 'retire')

    def _mutate(self, payload, action):
        draft = action == 'draft'
        required = {'revision', 'id', 'item'} if draft else {'revision', 'id'}
        if not isinstance(payload, dict) or set(payload) != required:
            raise ValueError('Invalid catalog operation')
        item = templates.normalize(payload['item']) if draft else None
        item_id = payload['id']
        if item_id is not None or not draft:
            templates.integer(item_id, 'id', 1, templates.MAX_ID)
        with self.lock:
            with self.database.connect() as db:
                state = self._state(db, lock=True)
                if not state['initialized']:
                    raise RuntimeError('Economy catalog has not been initialized')
                if type(payload['revision']) is not int or payload['revision'] != state['revision']:
                    raise ValueError('Catalog changed. Refresh before retrying.')
                if item_id is None:
                    if db.execute('SELECT 1 FROM economy_items WHERE slug = %s',
                                  (item['slug'],)).fetchone():
                        raise ValueError('Item slug is already registered')
                    sku = self._allocate_sku(db, item['kind'])
                    item_id = db.execute('INSERT INTO economy_items (slug, sku) VALUES (%s, %s) RETURNING item_id',
                                         (item['slug'], sku)).fetchone()['item_id']
                row = db.execute('SELECT * FROM economy_items WHERE item_id = %s', (item_id,)).fetchone()
                if not row or row['retired_at'] is not None:
                    raise ValueError('Unknown or retired item')
                if draft:
                    if item['slug'] != row['slug']:
                        raise ValueError('Item slug is immutable')
                    previous = row['published_revision'] or row['draft_revision']
                    if previous and self._definition(db, item_id, previous)['kind'] != item['kind']:
                        raise ValueError('Item type is immutable')
                    newer = db.execute('SELECT COALESCE(max(revision), 0) + 1 AS revision '
                                       'FROM economy_item_revisions WHERE item_id = %s',
                                       (item_id,)).fetchone()['revision']
                    self._append(db, item_id, item, newer)
                    db.execute('UPDATE economy_items SET draft_revision = %s WHERE item_id = %s',
                               (newer, item_id))
                elif action == 'publish':
                    if not row['draft_revision']:
                        raise ValueError('Item has no draft to publish')
                    self._check_assets(self._definition(db, item_id, row['draft_revision']),
                                       *self._references())
                    db.execute('UPDATE economy_items SET published_revision = draft_revision, '
                               'draft_revision = NULL WHERE item_id = %s', (item_id,))
                else:
                    if not row['published_revision']:
                        raise ValueError('Only a published item can be retired')
                    db.execute('UPDATE economy_items SET retired_at = now(), draft_revision = NULL '
                               'WHERE item_id = %s', (item_id,))
                db.execute('UPDATE economy_catalog_state SET revision = revision + 1')
            warning = None
            if not draft:
                try:
                    self.export()
                except (OSError, ValueError, RuntimeError) as error:
                    warning = f'Catalog change committed. Runtime export failed: {error}'
            return dict(self.snapshot(), savedId=item_id, exportWarning=warning)

    def _definition(self, db, item_id, revision):
        row = db.execute('SELECT * FROM economy_catalog_revisions WHERE item_id = %s AND revision = %s',
                         (item_id, revision)).fetchone()
        return self._item(row)

    def _projection(self, db, state):
        if not state['initialized']:
            raise RuntimeError('Economy catalog has not been initialized')
        rows = db.execute("""
            SELECT * FROM economy_published_items
            ORDER BY item_id
        """).fetchall()
        return templates.validate(dict(schemaVersion=1, revision=state['revision'],
                                       items=[dict(self._item(row), id=row['item_id'],
                                                   retired=row['retired_at'] is not None) for row in rows]))

    def export(self):
        with self.database.connect() as db:
            data = self._projection(db, self._state(db, lock=True))
            atomic_text(self.root / templates.MANIFEST, templates.encoded(data))
            atomic_text(self.root / templates.RUNTIME, templates.compiled(data))

    def verify(self):
        with self.database.connect() as db:
            data = self._projection(db, self._state(db, lock=True))
            # Draft edits advance the editorial revision without affecting the published runtime.
            if templates.compiled(data) != (self.root / templates.RUNTIME).read_text(encoding='utf-8'):
                raise ValueError('Economy Runtime projection is stale')
