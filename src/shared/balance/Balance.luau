--!strict
local Registry = require(script.Parent:WaitForChild("BalanceRegistry"))
local Balance = {}
Balance.Rules = Registry.rules
Balance.Test = Registry.test
Balance.Weapons = Registry.weapons
Balance.Monsters = Registry.monsters
Balance.Skills = Registry.skills
Balance.RarityTiers = Registry.rarityTiers
function Balance.RarityLabel(tier: any): string?
    if type(tier) ~= "string" then return nil end
    if tier ~= "common" and not table.find(Balance.RarityTiers, tier) then return nil end
    return string.upper(string.sub(tier, 1, 1)) .. string.sub(tier, 2)
end
local skills: {[string]: any} = {}
for _, skill in ipairs(Registry.skills) do skills[skill.id] = skill end
function Balance.Skill(id: string): any? return skills[id] end
Balance.MaxLevel = #Registry.levels
Balance.Armors = Registry.armor
Balance.Grade = require(script.Parent:WaitForChild("EquipmentGrade"))
local weapons: {[string]: any} = {}
local monsters: {[string]: any} = {}
local primaryMonsterByModel: {[string]: any} = {}
local monstersByType: {[string]: {[number]: any}} = {melee={}, ranged={}}
local referenceMonsters: {any} = {}
local armor: {[string]: any} = {}
local thresholds: {number} = {0}
for _, row in ipairs(Registry.weapons) do weapons[row.id] = row end
for index, row in ipairs(Registry.monsters) do
    monsters[row.id] = row
    -- Database keeps the original melee/ranged calibration matrix as the first 2*MaxLevel rows.
    if index <= 2 * Balance.MaxLevel then
        monstersByType[row.type][row.level] = row
        table.insert(referenceMonsters, row)
    end
    local slug = Registry.monsterModels[row.id]
    if slug and not primaryMonsterByModel[slug] then primaryMonsterByModel[slug] = row end
end
Balance.ReferenceMonsters = table.freeze(referenceMonsters)
for _, row in ipairs(Registry.armor) do armor[row.id] = row end
for level = 2, #Registry.levels do
    thresholds[level] = thresholds[level - 1] + Registry.levels[level - 1].xpNext
end
function Balance.NormalizeXP(value: any): number
    local xp = tonumber(value)
    if not xp or xp ~= xp or xp == math.huge or xp == -math.huge then return 0 end
    return math.clamp(math.floor(xp), 0, thresholds[#thresholds])
end
function Balance.NormalizeGold(value: any): number
    local gold = tonumber(value)
    if not gold or gold ~= gold or gold == math.huge or gold == -math.huge then return 0 end
    return math.clamp(math.floor(gold), 0, 9007199254740991)
end
function Balance.LevelForXP(value: any): number
    local xp = Balance.NormalizeXP(value)
    for level = #thresholds, 1, -1 do
        if xp >= thresholds[level] then return level end
    end
    return 1
end
function Balance.Level(level: number): any
    return Registry.levels[math.clamp(math.floor(level), 1, #Registry.levels)]
end
function Balance.BaseDamageAt(level: number): number
    return Registry.rules.baseDamage + Balance.Level(level).attackBonus
end
function Balance.Threshold(level: number): number
    return thresholds[math.clamp(math.floor(level), 1, #thresholds)]
end
function Balance.WeaponForModel(slug: string): any?
    return weapons[Registry.weaponBindings[slug] or ""]
end

function Balance.Weapon(id: string): any?
    return weapons[id]
end
function Balance.Monster(id: string): any?
    return monsters[id]
end
-- Explicit profile ID only; rarity never changes the authored loot table.
local EMPTY_DEBUFFS = table.freeze({})
function Balance.MonsterDebuffs(id: string): any
    return Registry.monsterDebuffs[id] or EMPTY_DEBUFFS
end
function Balance.MonsterLoot(id: string): any
    local profiles = Registry.monsterLoot
    return if profiles then profiles[id] or {} else {}
end
function Balance.MonsterAt(level: number, kind: string): any?
    local rows = monstersByType[kind]
    return if rows then rows[level] else nil
end
-- The calibration curve remains stable even when an encounter changes behavior.
function Balance.ResolveMonsterCombat(row: any, meleeOnly: boolean?): (string, number)
    local kind = row.combatType or row.type
    if meleeOnly and kind == "ranged" then
        local melee = assert(Balance.MonsterAt(row.level, "melee"), "Missing melee reference for encounter")
        return "melee", melee.attackRange
    end
    return kind, row.attackRange
end
function Balance.WeaponDamage(row: any, upgrade: number): number
    local rank = math.clamp(math.floor(upgrade), 0, Registry.rules.maxUpgrade)
    return math.floor(row.damage * (1 + rank * Registry.rules.upgradePercent / 100) + 0.5)
end
function Balance.MonsterForModel(slug: string): any?
    return primaryMonsterByModel[slug]
end
function Balance.MonsterModel(id: string): string?
    return Registry.monsterModels[id]
end
function Balance.MonsterStub(): (string, string)
    local kind, slug = string.match(Registry.monsterStub, "^(%a+):(.+)$")
    local actorKind = if kind == "npc" then "NPC" else "Monster"
    return actorKind, slug or ""
end
function Balance.Armor(id: string): any?
    return armor[id]
end
return table.freeze(Balance)
