--!strict
-- M792: numeric stats only. Never return another monster's identity/behavior.
local RarityBalance = {}

function RarityBalance.Resolve(base: any, tier: any, baseAt: (number, string) -> any?, offsets: any, curve: any): any
    assert(type(base) == "table", "Monster rarity requires a base balance row")
    if tier == nil then tier = "origin" end
    assert(type(tier) == "string" and offsets[tier] ~= nil, "Unknown monster rarity")
    local level = base.level
    assert(type(level) == "number" and level >= 1 and level <= curve.baseLevelCap
        and level == math.floor(level), "Invalid base monster level")
    assert(curve.extension[base.type], "Invalid base monster combat type")
    local effective = level + offsets[tier]
    local stats = base
    if tier ~= "origin" then
        local authored = baseAt(level, base.type)
        assert(authored and authored.id == base.id, "Rarity requires an authored base monster ID")
        assert(effective <= curve.maxEffectiveLevel, "Monster rarity level out of range")
        if effective <= curve.baseLevelCap then
            stats = baseAt(effective, base.type)
        else
            stats = curve.extension[base.type][effective - curve.baseLevelCap]
        end
        assert(stats and stats.level == effective, "Missing monster rarity stats")
    end
    return table.freeze({effectiveLevel = effective, hp = stats.hp, damage = stats.damage,
        critChance = stats.critChance, xp = stats.xp, gold = stats.gold})
end

return table.freeze(RarityBalance)
