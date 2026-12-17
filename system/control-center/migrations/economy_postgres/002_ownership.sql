CREATE TABLE economy_inventories (
    character_id uuid PRIMARY KEY,
    account_id bigint NOT NULL CHECK (account_id > 0),
    revision bigint NOT NULL DEFAULT 0 CHECK (revision >= 0)
);

CREATE TABLE economy_inventory_slots (
    character_id uuid NOT NULL REFERENCES economy_inventories(character_id),
    slot smallint NOT NULL CHECK (slot > 0),
    item_id integer NOT NULL REFERENCES economy_items(item_id),
    quantity integer NOT NULL CHECK (quantity > 0),
    instance_id uuid UNIQUE,
    PRIMARY KEY (character_id, slot),
    CHECK (instance_id IS NULL OR quantity = 1)
);

CREATE TABLE economy_operations (
    operation_id uuid PRIMARY KEY,
    request_hash char(64) NOT NULL,
    source varchar(96) NOT NULL,
    request jsonb NOT NULL,
    result jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE economy_operation_characters (
    character_id uuid NOT NULL,
    operation_id uuid NOT NULL REFERENCES economy_operations(operation_id),
    PRIMARY KEY (character_id, operation_id)
);
