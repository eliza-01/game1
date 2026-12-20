CREATE TABLE skill_catalog_state (
    singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
    revision integer NOT NULL DEFAULT 1 CHECK (revision > 0)
);
INSERT INTO skill_catalog_state (revision) VALUES (1);

CREATE TABLE skill_definitions (
    skill_id varchar(64) PRIMARY KEY CHECK (skill_id ~ '^[a-z][a-z0-9_]*$'),
    definition jsonb NOT NULL CHECK (jsonb_typeof(definition) = 'object')
);

INSERT INTO skill_definitions (skill_id, definition) VALUES ('sweet_home',
    jsonb_build_object('id', 'sweet_home', 'kind', 'spell', 'rank', 1,
        'castMs', 3000, 'cooldownMs', 30000, 'iconKey', 'DoorOpen',
        'name', jsonb_build_object('en-us', 'Sweet Home', 'ru-ru', 'Домой'),
        'description', jsonb_build_object('en-us', 'Return to the square or your plot.',
                                          'ru-ru', 'Возвращение на площадь или свой участок.'),
        'effect', jsonb_build_object('type', 'teleport', 'destinations', jsonb_build_array('square', 'plot'))));
