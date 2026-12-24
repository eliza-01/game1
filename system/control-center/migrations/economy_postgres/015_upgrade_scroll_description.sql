-- Remove the obsolete fixed +0 promise; recovery rank is authored in Mechanics.
WITH changed AS (
    UPDATE economy_item_revisions r
    SET description=replace(r.description,' A failed attempt resets its upgrade level to zero.','')
    FROM economy_items i
    WHERE r.item_id=i.item_id
      AND i.slug IN ('upgrade_scroll_d','upgrade_scroll_c','upgrade_scroll_b','upgrade_scroll_a','upgrade_scroll_s','upgrade_scroll_s_plus','upgrade_scroll_ss','upgrade_scroll_ss_plus','upgrade_scroll_sss','upgrade_scroll_sss_plus')
      AND r.description LIKE '% A failed attempt resets its upgrade level to zero.'
    RETURNING r.item_id
)
UPDATE economy_catalog_state SET revision=revision+1 WHERE singleton AND EXISTS(SELECT 1 FROM changed);
