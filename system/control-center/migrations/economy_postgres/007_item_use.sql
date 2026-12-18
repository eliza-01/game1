-- Usability belongs to a material's immutable revision, not to ownership.
-- A row with NULL restore_hp is an editorial intention, not a game action.
CREATE TABLE economy_item_use_revisions (
    item_id integer NOT NULL,
    revision integer NOT NULL,
    kind text NOT NULL DEFAULT 'material' CHECK (kind = 'material'),
    restore_hp integer CHECK (restore_hp BETWEEN 1 AND 10000),
    PRIMARY KEY (item_id, revision),
    FOREIGN KEY (item_id, revision, kind) REFERENCES economy_item_revisions(item_id, revision, kind)
);

-- Keep an older Host Agent from publishing a pending use while it is being upgraded.
CREATE FUNCTION economy_require_published_item_use_effect() RETURNS trigger LANGUAGE plpgsql AS $item_use$
BEGIN
    IF EXISTS (SELECT 1 FROM economy_item_use_revisions u
               WHERE u.item_id = NEW.item_id AND u.revision = NEW.published_revision AND u.restore_hp IS NULL) THEN
        RAISE EXCEPTION 'Set an effect before publishing a usable item';
    END IF;
    RETURN NEW;
END;
$item_use$;
CREATE TRIGGER economy_published_item_use_effect BEFORE INSERT OR UPDATE OF published_revision ON economy_items
FOR EACH ROW EXECUTE FUNCTION economy_require_published_item_use_effect();
