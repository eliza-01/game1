"""Published item catalog and editorial revisions backed by PostgreSQL."""
import json
from pathlib import Path
from threading import RLock

from . import item_catalog as templates
from .economy_postgres import EconomyDatabase
from . import rarity_contract, tool_profiles
from .sound_timelines import atomic_text
from .registered_item_projection import REGISTERED_SCHEMA, registered_rows


class CatalogChanged(ValueError):
    """An authoring request lost its catalog revision compare-and-swap."""


class EconomyCatalog:
    runtime_schema = REGISTERED_SCHEMA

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
                bootstrap_registered = seed['schemaVersion'] == REGISTERED_SCHEMA
                for item in seed['items']:
                    definition = dict(item)
                    item_id = definition.pop('id')
                    retired = definition.pop('retired', False)
                    sku = definition.pop('sku', None) if bootstrap_registered else self._allocate_sku(db, item['kind'])
                    if bootstrap_registered:
                        db.execute("""
                            INSERT INTO economy_item_sku_counters VALUES (%s,%s)
                            ON CONFLICT (kind) DO UPDATE SET last_number=GREATEST(
                              economy_item_sku_counters.last_number,EXCLUDED.last_number)
                        """, (item['kind'],int(sku.split('-',1)[1])))
                    db.execute('INSERT INTO economy_items (item_id, slug, sku) VALUES (%s, %s, %s)',
                               (item_id, item['slug'], sku))
                    self._append(db, item_id, definition, 1)
                    # A generated registered snapshot is not a backup of approvals/history.
                    # Never synthesize publication from those rows on a clean database.
                    field = 'draft_revision' if bootstrap_registered else 'published_revision'
                    db.execute('UPDATE economy_items SET '+field+
                               ' = 1, retired_at = CASE WHEN %s THEN now() END WHERE item_id = %s',
                               (retired,item_id))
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
        weapons = self._balance_profiles()
        rows = db.execute("""
            SELECT DISTINCT ON (e.balance_id) e.item_id, e.revision, e.balance_id
            FROM economy_equipment_revisions e
            JOIN economy_items i USING (item_id)
            WHERE e.kind IN ('weapon','tool') AND e.balance_id <> '' AND i.retired_at IS NULL
              AND e.revision = COALESCE(i.published_revision, i.draft_revision)
            ORDER BY e.balance_id, (i.published_revision IS NOT NULL) DESC, i.item_id
        """).fetchall()
        for link in rows:
            row = weapons.get(link['balance_id'])
            if not row:
                continue
            recipe = row.get('recipe') or {}
            grade_code, required = self._grade(row['level'])
            stale = db.execute(
                'SELECT item_id, revision FROM economy_weapon_balance_revisions '
                'WHERE balance_id = %s AND (item_id, revision) <> (%s, %s)',
                (row['id'], link['item_id'], link['revision'])).fetchall()
            for old in stale:
                db.execute('DELETE FROM economy_weapon_grade_revisions WHERE item_id = %s AND revision = %s',
                           (old['item_id'], old['revision']))
                db.execute('DELETE FROM economy_weapon_balance_revisions WHERE item_id = %s AND revision = %s',
                           (old['item_id'], old['revision']))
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
                WHERE (economy_weapon_balance_revisions.balance_id, economy_weapon_balance_revisions.level, economy_weapon_balance_revisions.weapon_type, economy_weapon_balance_revisions.rarity, economy_weapon_balance_revisions.damage, economy_weapon_balance_revisions.price, economy_weapon_balance_revisions.attack_speed_delta, economy_weapon_balance_revisions.radius, economy_weapon_balance_revisions.arc, economy_weapon_balance_revisions.upgrade_price, economy_weapon_balance_revisions.crit_chance, economy_weapon_balance_revisions.gathering_power, economy_weapon_balance_revisions.recipe_sword_balance_id, economy_weapon_balance_revisions.recipe_quantity, economy_weapon_balance_revisions.recipe_fee) IS DISTINCT FROM (excluded.balance_id, excluded.level, excluded.weapon_type, excluded.rarity, excluded.damage, excluded.price, excluded.attack_speed_delta, excluded.radius, excluded.arc, excluded.upgrade_price, excluded.crit_chance, excluded.gathering_power, excluded.recipe_sword_balance_id, excluded.recipe_quantity, excluded.recipe_fee)
            """, (link['item_id'], link['revision'], row['id'], row['level'], row['type'],
                   rarity_contract.canonical(row['rarity'], rarity_contract.WEAPON_RARITIES), row['damage'], row['price'], row['attackSpeedDelta'],
                   row['radius'], row['arc'], row['upgradePrice'], row['critChance'],
                   row.get('gatheringPower'), recipe.get('swordId'), recipe.get('quantity'),
                   recipe.get('fee')))
            db.execute("""
                INSERT INTO economy_weapon_grade_revisions (item_id, revision, grade_code, required_level)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (item_id, revision) DO UPDATE
                  SET grade_code=excluded.grade_code, required_level=excluded.required_level
                WHERE (economy_weapon_grade_revisions.grade_code, economy_weapon_grade_revisions.required_level) IS DISTINCT FROM (excluded.grade_code, excluded.required_level)
            """, (link['item_id'], link['revision'], grade_code, required))

    @staticmethod
    def _grade(level):
        return tool_profiles.equipment_grade(level)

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
        if 'use' in item:
            db.execute('INSERT INTO economy_item_use_revisions (item_id, revision, restore_hp) VALUES (%s, %s, %s)',
                       (item_id, revision, item['use'].get('amount')))
        if item['kind'] in templates.EQUIPMENT_KINDS:
            db.execute('INSERT INTO economy_equipment_revisions VALUES (%s, %s, %s, %s, %s)',
                       (item_id, revision, item['kind'], item['modelSlug'], item['balanceId']))

    @staticmethod
    def _item(row):
        item = {key: row[key] for key in ('slug', 'kind', 'subtype', 'name', 'description')}
        item.update(iconKey=row['icon_key'], weightGrams=row['weight_grams'],
                    referencePrice=row['reference_price'], maxStack=row['max_stack'],
                    permissions={key: row[key] for key in templates.FLAGS})
        if row.get('usable'):
            amount = row['restore_hp']
            item['use'] = dict(effect='pending') if amount is None else dict(effect='restore_hp', amount=amount)
        if item['kind'] in templates.EQUIPMENT_KINDS:
            item.update(modelSlug=row['model_slug'], balanceId=row['balance_id'])
        return item

    @staticmethod
    def _allocate_sku(db, kind):
        prefix = {'material': 'MAT', 'weapon': 'WPN', 'tool': 'TOOL', 'armor': 'ARM', 'currency': 'CUR'}[kind]
        row = db.execute("""
            INSERT INTO economy_item_sku_counters VALUES (%s, 1)
            ON CONFLICT (kind) DO UPDATE
            SET last_number = economy_item_sku_counters.last_number + 1
            RETURNING last_number
        """, (kind,)).fetchone()
        return f"{prefix}-{row['last_number']:06d}"

    def _balance_profiles(self):
        source = json.loads((self.root / 'config/balance/gameplay.json').read_text(encoding='utf-8'))
        return {row['id']: row for row in source['weapons']}

    def _equipment_profiles(self):
        source=json.loads((self.root/'config/balance/gameplay.json').read_text(encoding='utf8'))
        return {**self._balance_profiles(), **tool_profiles.load(self.root), **{r['id']:dict(r,type='armor') for r in source['armor']}}

    def _armor_sets(self):
        path=self.root/'assets/manifests/armor-equipment.json'
        return {key:dict(name=row['name'],type=row['type'],archetypes={archetype:True for archetype in row['archetypes']}) for key,row in json.loads(path.read_text(encoding='utf8'))['sets'].items()} if path.exists() else {}

    def _check_profile_kind(self, item):
        if item['kind'] in templates.EQUIPMENT_KINDS and item['balanceId']:
            profile = self._equipment_profiles().get(item['balanceId'])
            if item['kind']=='armor' and (profile is None or profile['type']!='armor'):
                raise ValueError('Select an Armor balance profile')
            if profile is not None and profile['type']=='armor' and item['kind']!='armor':
                raise ValueError('Armor profiles require Armor item type')
            if profile is not None and item['kind'] == 'weapon' and profile['type'] == 'fishing_rod':
                raise ValueError('Fishing rods require Tool, not Weapon')

    def _models(self):
        return {row['slug']: row for row in self.weapons.list()}

    @staticmethod
    def _model_ready(model):
        if not model:
            return False
        asset_id = str(model.get('model_asset_id') or '')
        return (asset_id.isascii() and asset_id.isdigit() and int(asset_id) > 0
                and bool(model.get('model_sha256'))
                and model['model_sha256'] == model.get('model_published_sha256')
                and model.get('moderation_state') == 'Approved')

    @classmethod
    def _check_assets(cls, item, models, profiles):
        if item['kind'] in ('material','currency'):
            return
        if not cls._model_ready(models.get(item['modelSlug'])):
            raise ValueError('Select a current approved weapon or tool model')
        if item['kind'] == 'weapon' and not item['balanceId']:
            raise ValueError('Weapons require a balance profile')
        if item['balanceId'] and item['balanceId'] not in profiles:
            raise ValueError('Select an existing balance profile')

    @classmethod
    def _balance_view(cls, profile):
        # The typed SQL import can predate an authoring edit; the current
        # balance document is the same source used by the gameplay projection.
        if profile is None:
            return None
        grade, required = cls._grade(profile['level'])
        if profile['type'] == 'armor':
            return dict(profile,grade=dict(code=grade,requiredLevel=required))
        if profile['type'] == 'fishing_rod':
            return dict(id=profile['id'], level=profile['level'], type=profile['type'],
                        grade=dict(code=grade, requiredLevel=required))
        fields = ('id', 'level', 'type', 'rarity', 'damage', 'price', 'attackSpeedDelta',
                  'radius', 'arc', 'upgradePrice', 'critChance')
        return dict({key: profile[key] for key in fields},
                    gatheringPower=profile.get('gatheringPower'), recipe=profile.get('recipe'),
                    grade=dict(code=grade, requiredLevel=required))

    def snapshot(self):
        with self.database.connect() as db:
            state = self._state(db, lock=True)
            if not state['initialized']:
                raise RuntimeError('Economy catalog has not been initialized')
            rows = db.execute("""
                SELECT r.*, i.sku, i.draft_revision, i.published_revision, i.retired_at,
                       published.model_slug AS published_model_slug,
                       u.item_id IS NOT NULL AS usable, u.restore_hp
                FROM economy_items i JOIN economy_catalog_revisions r
                ON (r.item_id, r.revision) =
                    (i.item_id, COALESCE(i.draft_revision, i.published_revision))
                LEFT JOIN economy_equipment_revisions published ON (published.item_id, published.revision)
                    = (i.item_id, i.published_revision)
                LEFT JOIN economy_item_use_revisions u ON (u.item_id, u.revision) = (r.item_id, r.revision)
                ORDER BY i.item_id
            """).fetchall()
        try:
            exported = templates.ItemCatalog(self.root).verify(registered=True)
            runtime_ready = exported['revision'] == state['revision']
        except (OSError,ValueError):
            runtime_ready = False
        models, profiles = self._models(), self._equipment_profiles()
        return {
            'revision': state['revision'],
            'items': [dict(self._item(row), id=row['item_id'], sku=row['sku'],
                           balance=self._balance_view(profiles.get(row['balance_id'])),
                           draftRevision=row['draft_revision'],
                           publishedRevision=row['published_revision'],
                           publishedModelSlug=row['published_model_slug'],
                           retired=row['retired_at'] is not None) for row in rows],
            'options': {'runtimeCatalogVersion': REGISTERED_SCHEMA, 'runtimeProjectionReady': runtime_ready,
                        'kinds': templates.KINDS, 'subtypes': templates.SUBTYPES,
                        'iconKeys': templates.ICON_KEYS,
                        'iconGroups': {name: list(keys) for name, keys in templates.ICON_GROUPS.items()},
                        'permissions': templates.FLAGS, 'maxRestoreHp': templates.MAX_RESTORE_HP,
                        'models': sorted(models), 'profiles': sorted(profiles),
                        'modelTypes': {slug: row.get('weapon_type') for slug, row in models.items()},
                         'profileTypes': {identity: row['type'] for identity, row in profiles.items()},
                        'profileKinds': {identity: 'armor' if row['type']=='armor' else 'tool' if row['type']=='fishing_rod' else 'weapon' for identity,row in profiles.items()},
                        'armorSets': self._armor_sets(),
                        'profileNames': {identity: row.get('name',identity) for identity,row in profiles.items()},
                        'profileGrades': {identity: self._grade(row['level'])[0] for identity,row in profiles.items()},
                        'assignableModels': sorted(slug for slug, row in models.items() if self._model_ready(row))},
        }

    def save(self, payload):
        return self._mutate(payload, 'draft')

    def bind_model(self, payload):
        return self._mutate(payload, 'model')

    def publish(self, payload):
        return self._mutate(payload, 'publish')

    def retire(self, payload):
        return self._mutate(payload, 'retire')

    def _mutate(self, payload, action):
        draft = action == 'draft'
        required = {'revision', 'id'}
        if draft:
            required.add('item')
        elif action == 'model':
            required.add('modelSlug')
        if not isinstance(payload, dict) or set(payload) != required:
            raise ValueError('Invalid catalog operation')
        item = templates.normalize(payload['item']) if draft else None
        if item is not None:
            self._check_profile_kind(item)
            if item['kind']=='armor' and item['modelSlug'] and item['modelSlug'] not in self._armor_sets():
                raise ValueError('Choose a registered Armor Set')
        model_slug = None
        if action == 'model':
            model_slug = templates.text(payload['modelSlug'], 'modelSlug', 64)
            if model_slug != payload['modelSlug']:
                raise ValueError('Select an existing model slug')
        item_id = payload['id']
        if item_id is not None or not draft:
            templates.integer(item_id, 'id', 1, templates.MAX_ID)
        with self.lock:
            changed = True
            with self.database.connect() as db:
                state = self._state(db, lock=True)
                if not state['initialized']:
                    raise RuntimeError('Economy catalog has not been initialized')
                if type(payload['revision']) is not int or payload['revision'] != state['revision']:
                    raise CatalogChanged('Catalog changed. Refresh before retrying.')
                if item_id is None:
                    item_id = self._register(db, item)
                row = db.execute('SELECT * FROM economy_items WHERE item_id = %s', (item_id,)).fetchone()
                if not row or row['retired_at'] is not None:
                    raise ValueError('Unknown or retired item')
                if draft:
                    if item['slug'] != row['slug']:
                        raise ValueError('Item slug is immutable')
                    previous = row['draft_revision'] or row['published_revision']
                    if previous:
                        baseline = self._definition(db,item_id,previous)
                        if baseline['kind'] != item['kind'] or (
                                baseline['kind'] == 'currency' and baseline['subtype'] == 'stack'
                                and item['subtype'] != 'stack'):
                            raise ValueError('Owned item type is immutable')
                        if item['maxStack'] < baseline['maxStack'] and db.execute(
                                'SELECT 1 FROM economy_inventory_slots WHERE item_id=%s AND quantity>%s LIMIT 1',
                                (item_id,item['maxStack'])).fetchone():
                            raise ValueError('Stack limit is below an existing inventory stack')
                    self._write_draft(db, item_id, item)
                elif action == 'model':
                    previous = row['draft_revision'] or row['published_revision']
                    if not previous:
                        raise ValueError('Item has no registered definition')
                    definition = self._definition(db, item_id, previous)
                    if definition['kind'] not in ('weapon','tool'):
                        raise ValueError('Only weapons and tools can bind a model')
                    if not self._model_ready(self._models().get(model_slug)):
                        raise ValueError('Select a current approved weapon or tool model')
                    # Preserve the exact effective definition and optional approval.
                    # Equipment stock projects the new registered revision, not the
                    # historical published_model_slug; publication is never invoked here.
                    changed = definition['modelSlug'] != model_slug
                    if changed:
                        self._write_draft(db, item_id, dict(definition, modelSlug=model_slug))
                elif action == 'publish':
                    if not row['draft_revision']:
                        raise ValueError('Item has no draft to publish')
                    definition = self._definition(db, item_id, row['draft_revision'])
                    templates.require_publishable(definition)
                    if definition['kind'] == 'currency':
                        raise ValueError('Registered currency stacks do not need Publish')
                    self._check_profile_kind(definition)
                    if definition['kind']=='armor':
                        if not self._armor_sets().get(definition['modelSlug'],{}).get('archetypes') or not definition['balanceId']:
                            raise ValueError('Armor requires a ready visual set and balance profile')
                    else:
                        self._check_assets(definition, self._models(), self._equipment_profiles())
                    db.execute('UPDATE economy_items SET published_revision = draft_revision, '
                               'draft_revision = NULL WHERE item_id = %s', (item_id,))
                elif action == 'retire':
                    # Same item lock order as balance editor: prevent a newly added
                    # reference racing retirement. No active definition is changed.
                    from . import game_balance
                    referenced = game_balance.loot_item_usage(game_balance.load(self.root), item_id)
                    if referenced:
                        raise ValueError('Remove item from monster loot first: ' + ', '.join(referenced))
                    # Preserve the last registered revision for existing possessions/history.
                    db.execute('UPDATE economy_items SET retired_at = now() WHERE item_id = %s', (item_id,))
                else:
                    raise ValueError('Invalid catalog operation')
                if changed:
                    db.execute('UPDATE economy_catalog_state SET revision = revision + 1')
            if not changed:
                view = self.snapshot()
                if view['options']['runtimeProjectionReady']:
                    return dict(view, savedId=item_id, exportWarning=None)
                # Retrying the current model can finish an interrupted export,
                # without incrementing either revision or changing any SQL rows.
            warning = None
            try:
                self.export()
            except (OSError, ValueError, RuntimeError) as error:
                warning = f'Catalog change committed. Runtime export failed: {error}'
            return dict(self.snapshot(), savedId=item_id, exportWarning=warning)

    def _register(self, db, item):
        if db.execute('SELECT 1 FROM economy_items WHERE slug = %s', (item['slug'],)).fetchone():
            raise ValueError('Item slug is already registered')
        sku = self._allocate_sku(db, item['kind'])
        return db.execute('INSERT INTO economy_items (slug, sku) VALUES (%s, %s) RETURNING item_id',
                          (item['slug'], sku)).fetchone()['item_id']

    def _write_draft(self, db, item_id, item):
        newer = db.execute('SELECT COALESCE(max(revision), 0) + 1 AS revision '
                           'FROM economy_item_revisions WHERE item_id = %s',
                           (item_id,)).fetchone()['revision']
        self._append(db, item_id, item, newer)
        db.execute('UPDATE economy_items SET draft_revision = %s WHERE item_id = %s', (newer, item_id))

    def _definition(self, db, item_id, revision):
        row = db.execute('''
            SELECT r.*, u.item_id IS NOT NULL AS usable, u.restore_hp
            FROM economy_catalog_revisions r
            LEFT JOIN economy_item_use_revisions u USING (item_id, revision)
            WHERE r.item_id = %s AND r.revision = %s
        ''', (item_id, revision)).fetchone()
        return self._item(row)

    def _projection(self, db, state):
        if not state['initialized']:
            raise RuntimeError('Economy catalog has not been initialized')
        rows = registered_rows(db)
        return templates.validate(dict(schemaVersion=REGISTERED_SCHEMA, revision=state['revision'],
                                       items=[dict(self._item(row), id=row['item_id'], sku=row['sku'],
                                                   retired=row['retired_at'] is not None) for row in rows]))

    def sync_armor_balances(self, db=None, rows=None):
        if db is None:
            with self.database.connect() as conn: return self.sync_armor_balances(conn, rows)
        rows=rows if rows is not None else json.loads((self.root/'config/balance/gameplay.json').read_text(encoding='utf8'))['armor']
        for row in rows:
            grade,required=self._grade(row['level'])
            db.execute("""INSERT INTO economy_armor_balance_profiles VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                ON CONFLICT(balance_id) DO UPDATE SET name=excluded.name,level=excluded.level,grade_code=excluded.grade_code,
                required_level=excluded.required_level,rarity=excluded.rarity,hp=excluded.hp,damage=excluded.damage,
                attack_speed_delta=excluded.attack_speed_delta,run_speed_delta=excluded.run_speed_delta,crit_chance=excluded.crit_chance,price=excluded.price""",
                (row['id'],row['name'],row['level'],grade,required,row['rarity'],row['hp'],row['damage'],row['attackSpeedDelta'],row['runSpeedDelta'],row['critChance'],row['price']))

    def export(self):
        with self.database.connect() as db:
            state=self._state(db, lock=True)
            self.sync_armor_balances(db)
            data = self._projection(db, state)
            atomic_text(self.root / templates.MANIFEST, templates.encoded(data))
            atomic_text(self.root / templates.RUNTIME, templates.compiled(data))

    def verify(self):
        with self.database.connect() as db:
            data = self._projection(db, self._state(db, lock=True))
            if (templates.encoded(data) != (self.root / templates.MANIFEST).read_text(encoding='utf-8')
                    or templates.compiled(data) != (self.root / templates.RUNTIME).read_text(encoding='utf-8')):
                raise ValueError('Registered Economy Runtime projection is stale; export with the updated Host Agent')
