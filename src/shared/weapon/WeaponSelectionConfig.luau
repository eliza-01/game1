--!strict
-- Temporary Playtest equipment menu. Turn off before enabling inventory-based
-- acquisition: this is not an ownership / entitlement service.
return table.freeze({
    Enabled = true,
    CooldownSeconds = 0.35,
    HotbarCooldownSeconds = 0.10, -- bounded equip requests, independent of sound duration
})
