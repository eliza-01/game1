CREATE TABLE game_localization_locales (
    locale text PRIMARY KEY,
    display_name text NOT NULL,
    position integer NOT NULL UNIQUE CHECK (position >= 0),
    is_default boolean NOT NULL
);
CREATE UNIQUE INDEX game_localization_default_locale ON game_localization_locales (is_default) WHERE is_default;

CREATE TABLE game_localization_keys (
    text_key text PRIMARY KEY,
    category text NOT NULL CHECK (category = split_part(text_key, '.', 1)),
    category_position integer NOT NULL CHECK (category_position >= 0),
    position integer NOT NULL CHECK (position >= 0),
    source text NOT NULL UNIQUE CHECK (length(trim(source)) > 0),
    UNIQUE (category, position)
);

CREATE TABLE game_localization_translations (
    text_key text NOT NULL REFERENCES game_localization_keys(text_key),
    locale text NOT NULL REFERENCES game_localization_locales(locale),
    translation text NOT NULL CHECK (length(trim(translation)) > 0 AND length(translation) <= 700),
    PRIMARY KEY (text_key, locale)
);
