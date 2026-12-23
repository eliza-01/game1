-- Shared world rarity colors (not monster health-bar colors).
local colors = table.freeze({
    common = Color3.fromRGB(200, 206, 216),
    uncommon = Color3.fromRGB(101, 182, 107),
    rare = Color3.fromRGB(88, 155, 245),
    mystic = Color3.fromRGB(182, 122, 241),
    immortal = Color3.fromRGB(230, 106, 96),
    hero = Color3.fromRGB(233, 188, 85),
})
return table.freeze({Get=function(tier: any): Color3?
    return if type(tier) == "string" then colors[tier] else nil
end})
