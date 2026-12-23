-- Common monsters intentionally have no rarity star.
local Palette = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("RarityPalette"))
local Rarity = {NormalColor = Color3.fromRGB(240, 55, 55)}
function Rarity.StarColor(tier: any): Color3?
    return if tier == "common" then nil else Palette.Get(tier)
end
return table.freeze(Rarity)
