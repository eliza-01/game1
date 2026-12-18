-- One catalog-only wallet type. No player or existing item revisions are updated.
ALTER TABLE economy_item_sku_counters DROP CONSTRAINT economy_item_sku_counters_kind_check,
    ADD CONSTRAINT economy_item_sku_counters_kind_check CHECK (kind IN ('material', 'weapon', 'tool', 'currency'));
ALTER TABLE economy_items DROP CONSTRAINT economy_items_sku_check,
    ADD CONSTRAINT economy_items_sku_check CHECK (sku ~ '^(MAT|WPN|TOOL|CUR)-[0-9]{6,}$');
ALTER TABLE economy_item_revisions DROP CONSTRAINT economy_item_revisions_check2,
    ADD CONSTRAINT economy_item_revisions_check2 CHECK (
        (kind = 'material' AND subtype IN ('raw', 'processed', 'component') AND max_stack BETWEEN 1 AND 1000000)
        OR (kind IN ('weapon', 'tool') AND subtype = 'equipment' AND max_stack = 1)
        OR (kind = 'currency' AND subtype = 'wallet' AND icon_key = 'Coins' AND max_stack = 1
            AND weight_grams = 0 AND reference_price = 0 AND NOT tradeable AND NOT droppable
            AND NOT destroyable AND NOT sellable AND NOT depositable)
    );

-- The old Host Agent can still access these tables until its separate reload.
CREATE FUNCTION economy_require_draft_wallet_currency() RETURNS trigger LANGUAGE plpgsql AS $wallet$
BEGIN
    IF NEW.published_revision IS NOT NULL AND (
        NEW.slug = 'gold' OR EXISTS (
            SELECT 1 FROM economy_item_revisions r
            WHERE (r.item_id,r.revision) = (NEW.item_id,NEW.published_revision) AND r.kind = 'currency'
        )
    ) THEN
        RAISE EXCEPTION 'Wallet currency is reference-only and cannot enter published items';
    END IF;
    RETURN NEW;
END;
$wallet$;
CREATE TRIGGER economy_draft_wallet_currency BEFORE INSERT OR UPDATE OF published_revision ON economy_items
FOR EACH ROW EXECUTE FUNCTION economy_require_draft_wallet_currency();
