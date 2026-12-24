-- One registered consumable per exact equipment grade. No existing item is changed.
DO $$
DECLARE
    g record;
    new_id integer;
    sku_no bigint;
    changed boolean := false;
BEGIN
    IF NOT (SELECT initialized FROM economy_catalog_state WHERE singleton FOR UPDATE) THEN RETURN; END IF;
    FOR g IN SELECT * FROM (VALUES ('D','d'),('C','c'),('B','b'),('A','a'),('S','s'),('S+','s_plus'),('SS','ss'),('SS+','ss_plus'),('SSS','sss'),('SSS+','sss_plus')) AS grades(code,suffix)
    LOOP
        IF EXISTS(SELECT 1 FROM economy_items WHERE slug='upgrade_scroll_'||g.suffix) THEN CONTINUE; END IF;
        INSERT INTO economy_item_sku_counters VALUES ('material',1)
            ON CONFLICT(kind) DO UPDATE SET last_number=economy_item_sku_counters.last_number+1
            RETURNING last_number INTO sku_no;
        INSERT INTO economy_items(slug,sku) VALUES ('upgrade_scroll_'||g.suffix,'MAT-'||lpad(sku_no::text,greatest(6,length(sku_no::text)),'0')) RETURNING item_id INTO new_id;
        INSERT INTO economy_item_revisions(item_id,revision,kind,subtype,name,description,icon_key,weight_grams,reference_price,max_stack,tradeable,droppable,destroyable,sellable,depositable)
        VALUES(new_id,1,'material','component','Upgrade Scroll ('||g.code||')','Upgrades a weapon of grade '||g.code||'. A failed attempt resets its upgrade level to zero.','upgrade_scroll_'||g.suffix,0,0,200,true,true,true,true,true);
        UPDATE economy_items SET draft_revision=1 WHERE item_id=new_id;
        changed := true;
    END LOOP;
    IF changed THEN UPDATE economy_catalog_state SET revision=revision+1 WHERE singleton; END IF;
END $$;
