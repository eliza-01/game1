-- Split the starter spell, keeping the latest authored timings, rank, visuals and sounds.
-- This migration shares the catalog lock order with SkillsCatalog.save; collisions abort, never overwrite.
DO $$
DECLARE
    source jsonb;
BEGIN
    PERFORM revision FROM skill_catalog_state WHERE singleton FOR UPDATE;
    SELECT definition INTO STRICT source FROM skill_definitions WHERE skill_id = 'sweet_home' FOR UPDATE;
    IF source->>'id' IS DISTINCT FROM 'sweet_home' OR source->'effect' IS DISTINCT FROM
        '{"type":"teleport","destinations":["square","plot"]}'::jsonb THEN
        RAISE EXCEPTION 'Unexpected Sweet Home definition; refusing to discard custom destination data';
    END IF;
    INSERT INTO skill_definitions (skill_id, definition)
    SELECT id, source || jsonb_build_object(
        'id', id, 'name', (source->'name') || jsonb_build_object('en-us', en, 'ru-ru', ru),
        'description', (source->'description') || jsonb_build_object('en-us', descr_en, 'ru-ru', descr_ru),
        'iconKey', 'skill.' || id,
        'effect', jsonb_build_object('type', 'teleport', 'destination', destination))
    FROM (VALUES
        ('town_teleport', 'square', 'Town Teleport', 'Телепорт в город', 'Teleport to the town square.', 'Переместиться на городскую площадь.'),
        ('house_teleport', 'plot', 'House Teleport', 'Телепорт домой', 'Teleport to your house or empty plot.', 'Переместиться к дому или на свой пустой участок.')
    ) AS spells(id, destination, en, ru, descr_en, descr_ru);
    DELETE FROM skill_definitions WHERE skill_id = 'sweet_home';
    UPDATE skill_catalog_state SET revision = revision + 1 WHERE singleton;
END $$;
