-- Full armor sets are unique inventory equipment, not four item rows.
ALTER TABLE economy_item_sku_counters DROP CONSTRAINT economy_item_sku_counters_kind_check,
 ADD CONSTRAINT economy_item_sku_counters_kind_check CHECK(kind IN ('material','weapon','tool','armor','currency'));
ALTER TABLE economy_items DROP CONSTRAINT economy_items_sku_check,
 ADD CONSTRAINT economy_items_sku_check CHECK(sku ~ '^(MAT|WPN|TOOL|ARM|CUR)-[0-9]{6,}$');
ALTER TABLE economy_item_revisions DROP CONSTRAINT economy_item_revisions_check2,
 ADD CONSTRAINT economy_item_revisions_check2 CHECK (
 (kind='material' AND subtype IN ('raw','processed','component') AND max_stack BETWEEN 1 AND 1000000)
 OR (kind IN ('weapon','tool','armor') AND subtype='equipment' AND max_stack=1)
 OR (kind='currency' AND subtype='wallet' AND icon_key='Coins' AND max_stack=1 AND weight_grams=0 AND reference_price=0 AND NOT tradeable AND NOT droppable AND NOT destroyable AND NOT sellable AND NOT depositable)
 OR (kind='currency' AND subtype='stack' AND max_stack BETWEEN 1 AND 1000000));
ALTER TABLE economy_equipment_revisions DROP CONSTRAINT economy_equipment_revisions_kind_check,
 ADD CONSTRAINT economy_equipment_revisions_kind_check CHECK(kind IN ('weapon','tool','armor'));

CREATE TABLE economy_armor_balance_profiles (
 balance_id varchar(64) PRIMARY KEY, name text NOT NULL, level integer NOT NULL CHECK(level BETWEEN 1 AND 100),
 grade_code varchar(8) NOT NULL, required_level integer NOT NULL, rarity varchar(32) NOT NULL,
 hp integer NOT NULL CHECK(hp>=0), damage integer NOT NULL CHECK(damage>=0), attack_speed_delta integer NOT NULL,
 run_speed_delta integer NOT NULL, crit_chance double precision NOT NULL, price integer NOT NULL CHECK(price>=0)
);
