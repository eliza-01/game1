-- Studio Play / command bar: all current profiles use only authored stats.
local shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance=require(shared:WaitForChild("balance"):WaitForChild("Balance"))
local Critical=require(shared:WaitForChild("balance"):WaitForChild("CriticalStats"))
local Initial=require(game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("monster"):WaitForChild("MonsterInitialAttributes"))
local numeric={HP="hp",MaxHP="hp",BaseMaxHP="hp",Damage="damage",RewardXP="xp",Level="level",AttackSpeed="attackSpeed"}
for _,row in ipairs(Balance.Monsters) do
    for _,test in ipairs({false,true}) do
        local m=Instance.new("Model")
        local record={balanceId=row.id,deathChase=false}
        if test then record.testOwner=123; record.testBalanceId=row.id; record.testKind="group" end
        Initial.Apply(m,{slug="fixture",stats={},behavior={}},record,"fixture")
        assert(m:GetAttribute("MonsterRarity")== (if test then nil else row.rarity),row.id.." rarity")
        assert(m:GetAttribute("MonsterBalanceId")==row.id)
        assert(m:GetAttribute("MonsterEffectiveLevel")==nil)
        for key,field in pairs(numeric) do assert(m:GetAttribute(key)==row[field],row.id.." "..key) end
        assert(m:GetAttribute("CritChance")==Critical.Chance(row.critChance))
        m:Destroy()
    end
end
print("PASS: "..#Balance.Monsters.." profiles, authored world and GP stats unchanged")
