-- D starts at level 1. Keep all item/instance IDs and established equip levels.
WITH changed_grade AS (
    UPDATE economy_weapon_grade_revisions
    SET grade_code = 'D'
    WHERE grade_code = 'Newbie'
    RETURNING item_id
), changed_name AS (
    UPDATE economy_item_revisions r
    SET name = CASE i.slug
        WHEN 'fishing_rod_newbie' THEN 'Fishing Rod (D, Lv.1)'
        WHEN 'fishing_rod_d' THEN 'Fishing Rod (D, Lv.10)'
        END
    FROM economy_items i
    WHERE r.item_id = i.item_id
      AND ((i.slug = 'fishing_rod_newbie' AND r.name = 'Fishing Rod (Newbie)')
        OR (i.slug = 'fishing_rod_d' AND r.name = 'Fishing Rod (D)'))
    RETURNING r.item_id
)
UPDATE economy_catalog_state SET revision = revision + 1
WHERE singleton AND (EXISTS (SELECT 1 FROM changed_grade) OR EXISTS (SELECT 1 FROM changed_name));
ALTER TABLE economy_weapon_grade_revisions
    ADD CONSTRAINT economy_weapon_grade_current_codes
    CHECK (grade_code IN ('D','C','B','A','S','S+','SS','SS+','SSS','SSS+'));
