-- Server Command Bar, Studio Play after Rojo Sync. Unparented fixtures only.
local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local folder = shared:WaitForChild("balance")
local Balance = require(folder:WaitForChild("Balance"))
local Registry = require(folder:WaitForChild("BalanceRegistry"))
local Critical = require(folder:WaitForChild("CriticalStats"))
local Initial = require(game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("monster"):WaitForChild("MonsterInitialAttributes"))
local definition = {slug="__m793_fixture", stats={Level=7, MaxHP=123, Damage=17}, behavior={}}
local numeric = {HP="hp", MaxHP="hp", BaseMaxHP="hp", Damage="damage", RewardXP="xp", RewardGold="gold"}
local changed = {MonsterRarity=true, MonsterEffectiveLevel=true, CritChance=true}
for key in pairs(numeric) do changed[key] = true end
local function initialize(record)
    local model = Instance.new("Model")
    model:SetAttribute("MonsterRarity", "stale_template")
    model:SetAttribute("MonsterEffectiveLevel", 999)
    local ok, err = pcall(Initial.Apply, model, definition, record, "m793_fixture")
    local result = model:GetAttributes()
    model:Destroy()
    assert(ok, tostring(err))
    return result
end
local function verify(row, tier, attrs)
    local level = row.level + Balance.MonsterRarityOffsets[tier]
    local expected = Balance.MonsterAt(level, row.type) or Registry.monsterRarityCurve.extension[row.type][level - Registry.monsterRarityCurve.baseLevelCap]
    assert(attrs.Level == row.level and attrs.MonsterEffectiveLevel == level and attrs.MonsterRarity == tier)
    assert(attrs.MonsterBalanceId == row.id and attrs.MonsterSlug == definition.slug)
    for key, field in pairs(numeric) do assert(attrs[key] == expected[field], row.id .. " " .. tier .. " " .. key) end
    assert(attrs.CritChance == Critical.Chance(expected.critChance))
end
local count = 0
for _, row in ipairs(Balance.Monsters) do
    local record = {balanceId=row.id, spawnId="m793_fixture", deathChase=false, homeRadiusStuds=87}
    local origin = initialize(record)
    verify(row, "origin", origin)
    for tier in pairs(Balance.MonsterRarityOffsets) do
        record.rarity = tier
        local attrs = initialize(record)
        verify(row, tier, attrs)
        for key, value in pairs(origin) do
            if not changed[key] then assert(attrs[key] == value, row.id .. " " .. tier .. " changed " .. key) end
        end
        for key in pairs(attrs) do
            if not changed[key] then assert(origin[key] ~= nil, "unexpected " .. key) end
        end
        count = count + 1
    end
end
assert(count == 420)
-- Explicit row identity wins over a placeholder visual. New instance, same zone.
local row = Balance.Monsters[1]
local uncommon = {balanceId=row.id, rarity="uncommon", deathChase=false}
local first, respawn = initialize(uncommon), initialize(uncommon)
verify(row, "uncommon", first); verify(row, "uncommon", respawn)
-- GP ordinary and Skilled calibrations ignore world rarity and keep their own stats.
local gpRows = {row}
for _, skilled in ipairs(Balance.SkilledMonsters) do table.insert(gpRows, skilled) end
for _, gp in ipairs(gpRows) do
    local attrs = initialize({testOwner=123, testBalanceId=gp.id, testKind="group", rarity="hero", deathChase=false})
    assert(attrs.MonsterRarity == nil and attrs.MonsterEffectiveLevel == gp.level and attrs.Level == gp.level)
    for key, field in pairs(numeric) do assert(attrs[key] == gp[field], gp.id .. " " .. key) end
    assert(attrs.CritChance == Critical.Chance(gp.critChance))
    assert(attrs.MonsterBalanceId == gp.id and attrs.MonsterSkillCaster == (gp.skills and true or nil))
end
local legacy = initialize({deathChase=false})
assert(legacy.MonsterRarity == "origin" and legacy.MonsterEffectiveLevel == nil and legacy.Level == 7)
assert(legacy.HP == 123 and legacy.Damage == 17 and legacy.RewardXP == 0 and legacy.RewardGold == 0)
assert(not pcall(initialize, {rarity="rare"}))
assert(not pcall(initialize, {balanceId=row.id, rarity="unknown"}))
assert(not pcall(initialize, {balanceId=row.id, rarity="hard"}))
print("[M793] PASS: 420 spawn attribute combinations; GP, legacy, fallback identity and respawn fixtures")
