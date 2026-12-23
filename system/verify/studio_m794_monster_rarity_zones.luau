-- Studio Play: validate generated zones without modifying the world.
local folder=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("balance")
local Balance=require(folder:WaitForChild("Balance"))
local Critical=require(folder:WaitForChild("CriticalStats"))
local monster=game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("monster")
local Initial=require(monster:WaitForChild("MonsterInitialAttributes"))
local zones=require(monster:WaitForChild("MonsterSpawnRegistry"))
for _,saved in ipairs(zones.records) do
    assert(saved.rarity==nil,"Zone must not own rarity")
    local row=saved.balanceId and assert(Balance.Monster(saved.balanceId)) or Balance.MonsterForModel(saved.monsterSlug or "")
    if row then
        local m=Instance.new("Model")
        local record=table.clone(saved); record.deathChase=false
        Initial.Apply(m,{slug=saved.monsterSlug,stats={},behavior={}},record,"fixture")
        assert(m:GetAttribute("MonsterRarity")==row.rarity)
        assert(m:GetAttribute("HP")==row.hp and m:GetAttribute("Damage")==row.damage and m:GetAttribute("RewardXP")==row.xp)
        assert(m:GetAttribute("CritChance")==Critical.Chance(row.critChance) and m:GetAttribute("Level")==row.level)
        m:Destroy()
    end
end
print("PASS: "..#zones.records.." actual zones inherit Database rarity")
