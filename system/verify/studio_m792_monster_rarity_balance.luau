-- Paste in Studio Play, Server Command Bar, after Rojo Sync. Read-only.
local balanceFolder = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("balance")
local Balance = require(balanceFolder:WaitForChild("Balance"))
local registry = require(balanceFolder:WaitForChild("BalanceRegistry"))
assert(Balance.MaxLevel == 35 and #Balance.Monsters == 70)
assert(Balance.MaxMonsterEffectiveLevel == 84 and Balance.MonsterAt(36, "melee") == nil)
local fields = {"hp", "damage", "critChance", "xp", "gold"}
local count = 0
for _, row in ipairs(Balance.Monsters) do
    for tier, offset in pairs(Balance.MonsterRarityOffsets) do
        local stats = Balance.ResolveMonsterRarity(row, tier)
        local level = row.level + offset
        local expected = Balance.MonsterAt(level, row.type)
            or registry.monsterRarityCurve.extension[row.type][level - registry.monsterRarityCurve.baseLevelCap]
        assert(stats.effectiveLevel == level and table.isfrozen(stats))
        for _, key in ipairs(fields) do assert(stats[key] == expected[key], row.id .. " " .. tier .. " " .. key) end
        assert(stats.id == nil and stats.attackSpeed == nil and stats.aggroRadiusStuds == nil)
        count += 1
    end
end
assert(count == 420)
assert(not pcall(Balance.ResolveMonsterRarity, Balance.Monsters[1], "unknown"))
assert(not pcall(Balance.ResolveMonsterRarity, Balance.Monsters[1], "hard"))
local tiers = {"origin"}
for _, tier in ipairs(Balance.RarityTiers) do table.insert(tiers, tier) end
for _, kind in ipairs({"melee", "ranged"}) do
    for _, tier in ipairs(tiers) do
        local result = Balance.ResolveMonsterRarity(Balance.MonsterAt(1, kind), tier)
        print("[M792]", kind, tier, "effective", result.effectiveLevel, "HP", result.hp,
            "ATK", result.damage, "Crit", result.critChance, "XP", result.xp, "Gold", result.gold)
    end
end
print("[M792] PASS: 420 rarity combinations; base cap and IDs unchanged")
