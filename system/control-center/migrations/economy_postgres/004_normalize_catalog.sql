DROP VIEW economy_published_items;

ALTER TABLE economy_item_revisions
    ADD COLUMN kind text,
    ADD COLUMN subtype text,
    ADD COLUMN name text,
    ADD COLUMN description text,
    ADD COLUMN icon_key text,
    ADD COLUMN weight_grams integer,
    ADD COLUMN reference_price integer,
    ADD COLUMN max_stack integer,
    ADD COLUMN tradeable boolean,
    ADD COLUMN droppable boolean,
    ADD COLUMN destroyable boolean,
    ADD COLUMN sellable boolean,
    ADD COLUMN depositable boolean;

UPDATE economy_item_revisions SET
    kind = definition->>'kind', subtype = definition->>'subtype',
    name = definition->>'name', description = definition->>'description',
    icon_key = definition->>'iconKey', weight_grams = (definition->>'weightGrams')::integer,
    reference_price = (definition->>'referencePrice')::integer,
    max_stack = (definition->>'maxStack')::integer,
    tradeable = (definition->'permissions'->>'tradeable')::boolean,
    droppable = (definition->'permissions'->>'droppable')::boolean,
    destroyable = (definition->'permissions'->>'destroyable')::boolean,
    sellable = (definition->'permissions'->>'sellable')::boolean,
    depositable = (definition->'permissions'->>'depositable')::boolean;

ALTER TABLE economy_item_revisions
    ALTER COLUMN kind SET NOT NULL,
    ALTER COLUMN subtype SET NOT NULL,
    ALTER COLUMN name SET NOT NULL,
    ALTER COLUMN description SET NOT NULL,
    ALTER COLUMN icon_key SET NOT NULL,
    ALTER COLUMN weight_grams SET NOT NULL,
    ALTER COLUMN reference_price SET NOT NULL,
    ALTER COLUMN max_stack SET NOT NULL,
    ALTER COLUMN tradeable SET NOT NULL,
    ALTER COLUMN droppable SET NOT NULL,
    ALTER COLUMN destroyable SET NOT NULL,
    ALTER COLUMN sellable SET NOT NULL,
    ALTER COLUMN depositable SET NOT NULL,
    ADD CHECK (length(name) BETWEEN 1 AND 80 AND length(description) <= 240),
    ADD CHECK (weight_grams BETWEEN 0 AND 1000000000 AND reference_price >= 0),
    ADD CHECK ((kind = 'material' AND subtype IN ('raw', 'processed', 'component')
                AND max_stack BETWEEN 1 AND 1000000)
            OR (kind IN ('weapon', 'tool') AND subtype = 'equipment' AND max_stack = 1)),
    ADD UNIQUE (item_id, revision, kind);

CREATE TABLE economy_equipment_revisions (
    item_id integer NOT NULL,
    revision integer NOT NULL,
    kind text NOT NULL CHECK (kind IN ('weapon', 'tool')),
    model_slug varchar(64) NOT NULL,
    balance_id varchar(64) NOT NULL,
    PRIMARY KEY (item_id, revision),
    FOREIGN KEY (item_id, revision, kind) REFERENCES economy_item_revisions(item_id, revision, kind)
);

INSERT INTO economy_equipment_revisions
SELECT item_id, revision, kind, definition->>'modelSlug', definition->>'balanceId'
FROM economy_item_revisions WHERE kind IN ('weapon', 'tool');

ALTER TABLE economy_item_revisions DROP COLUMN definition;

CREATE VIEW economy_catalog_revisions AS
SELECT r.*, i.slug, e.model_slug, e.balance_id
FROM economy_item_revisions r
JOIN economy_items i USING (item_id)
LEFT JOIN economy_equipment_revisions e USING (item_id, revision);

CREATE VIEW economy_published_items AS
SELECT r.*, i.sku, i.published_revision, i.retired_at
FROM economy_items i JOIN economy_catalog_revisions r
ON (r.item_id, r.revision) = (i.item_id, i.published_revision);
