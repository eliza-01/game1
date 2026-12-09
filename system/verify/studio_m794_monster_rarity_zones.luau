-- Studio Play / Server Command Bar after saving zones and Rojo Sync.
-- Validate actual generated zone records without spawning or modifying the world.
local folder = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("balance")
local Balance = require(folder:WaitForChild("Balance"))
local Registry = require(folder:WaitForChild("BalanceRegistry"))
local Critical = require(folder:WaitForChild("CriticalStats"))
local monster = game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("monster")
local Initial = require(monster:WaitForChild("MonsterInitialAttributes"))
local zones = require(monster:WaitForChild("MonsterSpawnRegistry"))
local count, boosted, legacy = 0, 0, 0
for _, saved in ipairs(zones.records) do
    local record = table.clone(saved)
    local tier = record.rarity or "origin"
    local base = record.balanceId and assert(Balance.Monster(record.balanceId), record.spawnId) or Balance.MonsterForModel(record.monsterSlug or "")
    assert(Balance.MonsterRarityOffsets[tier] ~= nil, "Unknown rarity: " .. record.spawnId)
    if not base then
        assert(tier == "origin", "Unbound rarity: " .. record.spawnId)
        legacy = legacy + 1
    else
        local level = base.level + Balance.MonsterRarityOffsets[tier]
        local expected = Balance.MonsterAt(level, base.type) or Registry.monsterRarityCurve.extension[base.type][level - Registry.monsterRarityCurve.baseLevelCap]
        -- No territory lookup is needed to verify the numeric spawn projection.
        record.deathChase = false
        local model = Instance.new("Model")
        local ok, err = pcall(Initial.Apply, model, {slug=record.monsterSlug or "", stats={}, behavior={}}, record, "m794_fixture")
        local attrs = model:GetAttributes()
        model:Destroy()
        assert(ok, tostring(err))
        assert(attrs.MonsterBalanceId == base.id and attrs.Level == base.level and attrs.MonsterEffectiveLevel == level and attrs.MonsterRarity == tier, record.spawnId)
        assert(attrs.HP == expected.hp and attrs.MaxHP == expected.hp and attrs.BaseMaxHP == expected.hp, record.spawnId .. " HP")
        assert(attrs.Damage == expected.damage and attrs.CritChance == Critical.Chance(expected.critChance), record.spawnId .. " attack")
        assert(attrs.RewardXP == expected.xp and attrs.RewardGold == expected.gold, record.spawnId .. " rewards")
        count = count + 1
        if tier ~= "origin" then boosted = boosted + 1 end
    end
end
print(("[M794] PASS: %d bound zone projections; %d boosted; %d unbound Origin zones"):format(count, boosted, legacy))
if boosted == 0 then print("[M794] No non-Origin zones saved; create a test zone and repeat before acceptance.") end
