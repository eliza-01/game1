table.freeze = function(t) return t end
math.clamp = function(n,a,b) return math.max(a, math.min(b,n)) end
local Registry = dofile(arg[2])
local Resolver = dofile(arg[3])
local rows, byType = {}, {melee={}, ranged={}}
for _, row in ipairs(Registry.monsters) do rows[row.id]=row; byType[row.type][row.level]=row end
for _, row in ipairs(Registry.resolvedSkilledMonsters) do rows[row.id]=row end
local Balance = {Monsters=Registry.monsters, SkilledMonsters=Registry.resolvedSkilledMonsters, MonsterRarityOffsets=Registry.monsterRarityOffsets}
function Balance.Monster(id) return rows[id] end
function Balance.MonsterForModel(slug)
    for _, row in ipairs(Registry.monsters) do
        if Registry.monsterModels[row.id] == slug then return row end
    end
    return nil
end
function Balance.MonsterAt(level, kind) return byType[kind][level] end
function Balance.ResolveMonsterCombat(row, meleeOnly)
    local kind = row.combatType or row.type
    if meleeOnly and kind == "ranged" then return "melee", Balance.MonsterAt(row.level, "melee").attackRange end
    return kind, row.attackRange
end
function Balance.ResolveMonsterRarity(row,tier) return Resolver.Resolve(row,tier,Balance.MonsterAt,Registry.monsterRarityOffsets,Registry.monsterRarityCurve) end
local Critical = {Chance=function(value) return math.clamp(value,0,Registry.rules.maxCritChance) end}
-- Service/module paths are only lookup boundaries in this fixture.
local path = {}; function path:WaitForChild(name) return setmetatable({name=name},{__index=path}) end
local root = setmetatable({}, {__index=path})
game = {GetService=function() return root end}
script = {Parent=root}
local DeathChase = {Configure=function(model, record, enabled) assert(not enabled); model:SetAttribute('MonsterDeathChase',false); model:SetAttribute('MonsterPursuitMode','HomeLeash') end}
local modules = {Balance=Balance, BalanceRegistry=Registry, CriticalStats=Critical, CharacterMovementConfig={DefaultRunSpeed=13}, MonsterDeathChasePolicy=DeathChase}
require = function(p) return assert(modules[p.name], p.name) end
local zero={}
Vector3={new=function(x,y,z) assert(type(x)=="number" and type(y)=="number" and type(z)=="number"); return zero end}
table.clone=function(t) local copy={} for k,v in pairs(t) do copy[k]=v end return copy end
Instance={new=function(kind)
    assert(kind=='Model'); local attrs={}
    return {SetAttribute=function(_,k,v) attrs[k]=v end,GetAttribute=function(_,k)return attrs[k]end,GetAttributes=function()return attrs end,Destroy=function()end}
end}
modules.MonsterInitialAttributes=dofile(arg[1])
if arg[5] then modules.MonsterSpawnRegistry=dofile(arg[5]) end
dofile(arg[4])
