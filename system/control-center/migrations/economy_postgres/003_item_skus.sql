CREATE TABLE economy_item_sku_counters (
    kind text PRIMARY KEY CHECK (kind IN ('material', 'weapon', 'tool')),
    last_number bigint NOT NULL CHECK (last_number > 0)
);

ALTER TABLE economy_items ADD COLUMN sku text;

WITH numbered AS (
    SELECT i.item_id, r.definition->>'kind' AS kind,
           row_number() OVER (PARTITION BY r.definition->>'kind' ORDER BY i.item_id) AS ordinal
    FROM economy_items i
    JOIN economy_item_revisions r ON (r.item_id, r.revision)
        = (i.item_id, COALESCE(i.published_revision, i.draft_revision))
)
UPDATE economy_items i
SET sku = CASE n.kind WHEN 'material' THEN 'MAT' WHEN 'weapon' THEN 'WPN' WHEN 'tool' THEN 'TOOL' END
          || '-' || lpad(n.ordinal::text, greatest(6, length(n.ordinal::text)), '0')
FROM numbered n WHERE i.item_id = n.item_id;

INSERT INTO economy_item_sku_counters (kind, last_number)
SELECT CASE split_part(sku, '-', 1)
           WHEN 'MAT' THEN 'material' WHEN 'WPN' THEN 'weapon' WHEN 'TOOL' THEN 'tool' END,
       max(split_part(sku, '-', 2)::bigint)
FROM economy_items GROUP BY 1;

ALTER TABLE economy_items ALTER COLUMN sku SET NOT NULL;
ALTER TABLE economy_items ADD UNIQUE (sku);
ALTER TABLE economy_items ADD CHECK (sku ~ '^(MAT|WPN|TOOL)-[0-9]{6,}$');
