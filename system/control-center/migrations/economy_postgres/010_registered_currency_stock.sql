-- Permit registered currency stacks in inventory metadata.
-- Old wallet revisions, publication fences, balances and item pointers stay untouched.
ALTER TABLE economy_item_revisions DROP CONSTRAINT economy_item_revisions_check2,
    ADD CONSTRAINT economy_item_revisions_check2 CHECK (
        (kind = 'material' AND subtype IN ('raw', 'processed', 'component') AND max_stack BETWEEN 1 AND 1000000)
        OR (kind IN ('weapon', 'tool') AND subtype = 'equipment' AND max_stack = 1)
        OR (kind = 'currency' AND subtype = 'wallet' AND icon_key = 'Coins' AND max_stack = 1
            AND weight_grams = 0 AND reference_price = 0 AND NOT tradeable AND NOT droppable
            AND NOT destroyable AND NOT sellable AND NOT depositable)
        OR (kind = 'currency' AND subtype = 'stack' AND max_stack BETWEEN 1 AND 1000000)
    );
