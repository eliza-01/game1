-- A grade is a property of the registered equipment profile, independent of rarity or upgrades.
local Balance = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("Balance"))

local Grade = {}

function Grade.Weapon(item): string?
    if not item or item.kind ~= "weapon" then return nil end
    local profile = Balance.Weapon(item.balanceId)
    if not profile or type(profile.level) ~= "number" then return nil end
    return Balance.Grade.ForLevel(profile.level)
end

return table.freeze(Grade)
