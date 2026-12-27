-- A grade is a property of the registered equipment profile, independent of rarity or upgrades.
local Balance = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("Balance"))

local Grade = {}
-- Grade display palette matches the authored upgrade-scroll indicators. It is
-- intentionally independent of rarity and the arena/model test tint.
local GREEN = Color3.fromRGB(101, 182, 107)
local BLUE = Color3.fromRGB(85, 153, 232)
local PURPLE = Color3.fromRGB(179, 120, 234)
local RED = Color3.fromRGB(234, 104, 100)
local GOLD = Color3.fromRGB(237, 195, 91)
local colors = table.freeze({
    D = GREEN, C = GREEN, B = BLUE, A = BLUE,
    S = PURPLE, ["S+"] = PURPLE, SS = RED, ["SS+"] = RED,
    SSS = GOLD, ["SSS+"] = GOLD,
})
function Grade.Color(grade: string?): Color3?
    return if grade then colors[grade] else nil
end

function Grade.Weapon(item): string?
    if not item or (item.kind ~= "weapon" and item.kind ~= "armor") then return nil end
    local profile = if item.kind=="armor" then Balance.Armor(item.balanceId) else Balance.Weapon(item.balanceId)
    if not profile or type(profile.level) ~= "number" then return nil end
    return Balance.Grade.ForLevel(profile.level)
end

return table.freeze(Grade)
