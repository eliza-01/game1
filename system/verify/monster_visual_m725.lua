local root=arg[1]
table.freeze=function(t)return t end
string.split=function(s,sep)local a={} for v in s:gmatch('[^%.]+')do a[#a+1]=v end return a end
typeof=type
local function obj(children)
    local o=children or {}
    function o:WaitForChild(k)return assert(self[k],k)end
    function o:FindFirstChild(k)return self[k]end
    return o
end
local function mod(value)return {value=value}end
local function profile()
    local s={}
    for _,k in ipairs({'walk','run','combat_idle','attack','death'})do s[k]={{animationId='rbxassetid://123',compatibleWith={'1hs'}}}end
    return {slots=s}
end
local gremlin={slug='gremlin',nameEn='Gremlin',status='PUBLISHED',serverStoragePath='ServerStorage.gremlin'}
local npc={slug='guard',nameEn='Guard',status='PUBLISHED',serverStoragePath='ServerStorage.guard'}
local monsters={gremlin=gremlin}
local animations={gremlin=profile()}
local npcs={guard=npc}
local npcAnimations={guard=profile()}
local stubKind,stubSlug='Monster','gremlin'
local balance={Monster=function(id)return {id=id,nameEn=id=='monster_0011' and 'Gremlin' or 'Toad'}end,MonsterModel=function(id)if id=='monster_0011' then return 'gremlin'end end,MonsterStub=function()return stubKind,stubSlug end}
local shared=obj({monster=obj({MonsterRegistry=mod({monsters=monsters}),MonsterAnimationRegistry=mod({profiles=animations})}),npc=obj({NpcRegistry=mod({npcs=npcs}),NpcAnimationRegistry=mod({profiles=npcAnimations})}),balance=obj({Balance=mod(balance)}),animation=obj({AnimationCompatibility=mod({Allowed=function(row,set)return row.compatibleWith[1]==set end})})})
local storage=obj({gremlin={IsA=function(_,kind)return kind=='Model'end},guard={IsA=function(_,kind)return kind=='Model'end}})
local world=obj({});shared.world=world;world.Parent=shared
require=function(m)return assert(m.value)end
script={Parent=world}
local catalog=dofile(root..'/src/shared/world/MnpcVisualCatalog.luau');world.MnpcVisualCatalog=mod(catalog)
local parent=obj({npc=obj({NpcEquipmentService=mod({Resolve=function()return {weaponSet='1hs'}end})})})
script={Parent={Parent=parent}}
game={GetService=function(_,k)if k=='ServerStorage'then return storage end return obj({Game1Shared=shared})end}
local resolver=dofile(root..'/src/server/monster/MonsterVisualResolver.luau')
assert(resolver.Resolve({balanceId='monster_0011'}).definition==gremlin)
assert(resolver.Resolve({balanceId='monster_0001'}).stub)
stubKind,stubSlug='NPC','guard'
local result=resolver.Resolve({balanceId='monster_0001'});assert(result.kind=='NPC' and result.stub and result.equipment.weaponSet=='1hs')
storage.guard=nil;assert(not resolver.Resolve({balanceId='monster_0001'}))
assert(resolver.Resolve({testOwner=1,monsterSlug='gremlin'}).definition==gremlin)
print('M725 resolver direct, NPC stub, missing template and GP passed')
shared.combat=obj({AttackTimelineConfig=mod({EndGuardSeconds=.03,ResolveRuntime=function(id)if id=='authored' then return {duration=1}end end})})
local timing=dofile(root..'/src/server/actor/ActorAttackTiming.luau')
assert(timing.Resolve({clipId='authored'},200).duration==1)
assert(not timing.Resolve({clipId='npc'},200))
assert(not timing.Resolve({clipId='npc'},200,function()return 0 end))
local resolved=timing.Resolve({clipId='npc'},200,function()return 2 end)
assert(resolved.duration==1.03 and resolved.playbackDuration==1 and resolved.events.Hit.time==.5)
