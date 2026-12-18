-- Inventory reward and acceptance in the same PostgreSQL transaction.
CREATE TABLE economy_purchase_quests (
    character_id uuid NOT NULL REFERENCES economy_inventories(character_id),
    quest_id varchar(64) NOT NULL,
    shop_id varchar(64) NOT NULL,
    target_npc_id varchar(80) NOT NULL,
    materials jsonb NOT NULL CHECK (jsonb_typeof(materials) = 'object' AND materials <> '{}'::jsonb),
    accepted_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    PRIMARY KEY (character_id, quest_id),
    CHECK (completed_at IS NULL OR completed_at >= accepted_at)
);
