CREATE TABLE economy_weapon_balance_revisions (
    item_id integer NOT NULL,
    revision integer NOT NULL,
    balance_id varchar(64) NOT NULL,
    level integer NOT NULL CHECK (level >= 1),
    weapon_type varchar(32) NOT NULL,
    rarity varchar(32) NOT NULL,
    damage integer NOT NULL CHECK (damage >= 0),
    price integer NOT NULL CHECK (price >= 0),
    attack_speed_delta integer NOT NULL,
    radius integer NOT NULL CHECK (radius >= 0),
    arc integer NOT NULL CHECK (arc BETWEEN 1 AND 360),
    upgrade_price integer NOT NULL CHECK (upgrade_price >= 0),
    crit_chance integer NOT NULL CHECK (crit_chance BETWEEN 0 AND 100),
    gathering_power integer,
    recipe_sword_balance_id varchar(64),
    recipe_quantity integer,
    recipe_fee integer,
    PRIMARY KEY (item_id, revision),
    FOREIGN KEY (item_id, revision) REFERENCES economy_item_revisions(item_id, revision),
    UNIQUE (balance_id),
    CHECK ((recipe_sword_balance_id IS NULL AND recipe_quantity IS NULL AND recipe_fee IS NULL)
        OR (recipe_sword_balance_id IS NOT NULL AND recipe_quantity >= 1 AND recipe_fee >= 0))
);

CREATE TABLE economy_weapon_grade_revisions (
    item_id integer NOT NULL,
    revision integer NOT NULL,
    grade_code varchar(8) NOT NULL,
    required_level integer NOT NULL CHECK (required_level >= 1),
    PRIMARY KEY (item_id, revision),
    FOREIGN KEY (item_id, revision) REFERENCES economy_weapon_balance_revisions(item_id, revision)
);
