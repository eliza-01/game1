--!strict
-- Static effects presets and identity shared by all heat sources. Numeric
-- tuning lives in one generated module owned by Mechanics -> Fireplace.
local Tuning = require(script.Parent:WaitForChild("FireplaceMechanicsTuning"))
local Config = {
    HouseAttachmentScales = Tuning.HouseAttachmentScales,
    HousePotFlameScale = 0.5, -- visual only; does not change heat or timers
    FuelDurationSeconds = Tuning.FuelDurationSeconds,
    CampfireDurationSeconds = Tuning.CampfireDurationSeconds,
    EmbersDurationSeconds = Tuning.EmbersDurationSeconds,
    CookingSecondsOnFire = Tuning.CookingSecondsOnFire,
    CookingSecondsOnEmbers = Tuning.CookingSecondsOnEmbers,
    WoodRequired = 5, -- existing displayed fuel cost, now debited from the actual inventory
    Light = table.freeze({
        Enabled = true,
        Shadows = false,
        Brightness = 2.3,
        Range = 11.0,
        Color = Color3.fromRGB(255, 175, 70),
    }),
    CampfireLight = table.freeze({
        Enabled = true,
        Shadows = false,
        Brightness = 2.0,
        Range = 18.0,
        Color = Color3.fromRGB(255, 145, 70),
    }),
    Steam = table.freeze({
        Rate = 11,
        Lifetime = NumberRange.new(1.4, 2.4),
        Speed = NumberRange.new(1.6, 2.4),
        SpreadAngle = Vector2.new(5, 5),
        Acceleration = Vector3.new(0, 3.5, 0),
    }),
}
return table.freeze(Config)
