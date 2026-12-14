-- Generated from config/mechanics/fireplace.json. Change in Mechanics / Sockets UI.
-- Keep this a pure, immutable value contract for server/client consumers.
return table.freeze({
    FuelDurationSeconds = 120,
    EmbersDurationSeconds = 120,
    CampfireDurationSeconds = 120,
    CookingSecondsOnFire = 30,
    CookingSecondsOnEmbers = 60,
    HouseAttachmentScales = table.freeze({
        ["house_level2_01"] = table.freeze({FuelScale = 0.5, PotScale = 0.5}),
    }),
})
