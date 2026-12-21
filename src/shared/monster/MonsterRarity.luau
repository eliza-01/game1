-- One monster star palette; missing, base and unknown tiers retain the normal display.
local colors = table.freeze({
    uncommon = Color3.fromRGB(101, 182, 107),
    rare = Color3.fromRGB(88, 155, 245),
    mystic = Color3.fromRGB(182, 122, 241),
    immortal = Color3.fromRGB(230, 106, 96),
    hero = Color3.fromRGB(233, 188, 85),
})
local Rarity = {NormalColor = Color3.fromRGB(240, 55, 55)}
function Rarity.StarColor(tier: any): Color3?
    return if type(tier) == "string" then colors[tier] else nil
end
return table.freeze(Rarity)
