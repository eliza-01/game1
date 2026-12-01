local Balance = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("Balance"))
local CharacterStatsConfig = {}
CharacterStatsConfig.RegenerationHPPerSecond = 1
CharacterStatsConfig.Default = table.freeze({
    Level = 1,
    MaxHP = Balance.Level(1).hp,
    Damage = Balance.Rules.baseDamage,
    Defense = Balance.Rules.baseDefense,
    AttackSpeed = Balance.Rules.baseAttackSpeed,
    RunSpeed = Balance.Rules.baseRunSpeed,
    CritChance = Balance.Rules.critChance,
    CritMultiplier = Balance.Rules.critMultiplier,
})
return table.freeze(CharacterStatsConfig)
