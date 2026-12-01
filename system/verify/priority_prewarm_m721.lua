-- Run the actual production modules under deterministic engine doubles.
table.freeze = function(t) return t end
local now, callbacks, batchLog, destroyed, fail, spawned = 0, {}, {}, 0, {}, 0
os.clock = function() return now end
local function row(id) return {animationId = 'rbxassetid://' .. id} end
local registries = {
    MonsterAnimationRegistry = {profiles = {a = {slots = {idle = {row(1)}, run = {row(2)}, attack = {row(3), row(4), row(5)}}}, b = {slots = {idle = {row(8)}, run = {row(9)}}}}},
    NpcAnimationRegistry = {profiles = {a = {slots = {idle = {row(1)}, run = {row(11)}}}, c = {slots = {idle = {row(12)}}}}},
    NativeActorLowerRegistry = {['monster|a|x'] = {assetId='6'}, ['npc|a|x'] = {assetId='13'}, ['monster|b|x']={assetId='10'}},
}
local function node(name) return {name=name, WaitForChild=function(_, name) return node(name) end} end
require = function(n) return assert(registries[n.name], n.name) end
local provider = {PreloadAsync=function(_, requests, cb)
    local ids = {}
    for _, request in ipairs(requests) do ids[#ids+1] = tonumber(request.AnimationId:match('%d+$')) end
    assert(#ids<=4)
    batchLog[#batchLog+1] = ids
    coroutine.yield() -- engine request may be pending while the player moves
    for _, id in ipairs(ids) do cb('rbxassetid://'..id, fail[id] and 'Failure' or 'Success') end
end}
game = {GetService=function(_, n) if n=='ContentProvider' then return provider end return node(n) end}
Enum = {AssetFetchStatus={Success='Success'}}
Instance = {new=function(kind) assert(kind=='Animation');return {Destroy=function() destroyed=destroyed+1 end} end}
warn = function() end
task = {spawn=function(f) spawned=spawned+1; callbacks[#callbacks+1]=coroutine.create(f) end, wait=coroutine.yield}
local function step()
    local co=callbacks[1];assert(co)
    local ok,err=coroutine.resume(co);assert(ok,err)
    if coroutine.status(co)=='dead' then table.remove(callbacks,1) end
end
local function drain() local n=0;while #callbacks>0 do step();n=n+1;assert(n<100) end end
local warm = dofile('src/client/character/animation/WorldAnimationPreloader.luau')
assert(spawned==0) -- no global start fetch
warm.Update({});assert(spawned==0)
warm.Update({['monster:a']=5,['monster:b']=50})
step();assert(table.concat(batchLog[1],',')=='1,2,3,4')
warm.Update({['npc:a']=2}); assert(spawned==1)
drain();assert(#batchLog==2 and table.concat(batchLog[2],',')=='11,13')
assert(destroyed==6)
-- Old in-flight fetch completes but departed profiles are not continued.
for _=1,100 do warm.Update({['npc:a']=2}) end
assert(spawned==1)
fail[12]=true
warm.Update({['npc:c']=1});drain();assert(#batchLog==3)
now=14;warm.Update({['npc:c']=1});assert(#callbacks==0)
now=15;fail[12]=false;warm.Update({['npc:c']=1});drain();assert(#batchLog==4)
warm.Update({['monster:a']=1});drain();assert(table.concat(batchLog[5],',')=='5,6')
warm.Update({['monster:b']=1});step();assert(table.concat(batchLog[6],',')=='8,9,10')
warm.Update({});drain();assert(#batchLog==6 and destroyed==13)
local policy=dofile('src/shared/combat/VisualAimReplicationPolicy.luau')
local mt={}
local function vec(x,y,z) return setmetatable({x=x,y=y,z=z},mt) end
mt.__sub=function(a,b) return vec(a.x-b.x,a.y-b.y,a.z-b.z) end
mt.__index=function(a,k)
    if k=='Magnitude' then return math.sqrt(a.x*a.x+a.y*a.y+a.z*a.z) end
    if k=='Dot' then return function(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end end
end
local origin,dir=vec(0,0,0),vec(1,0,0)
local function dirAt(d) return vec(math.cos(math.rad(d)),math.sin(math.rad(d)),0) end
local state={sequence=0,sentAt=0}
assert(policy.ShouldSend(state,1,0,.12,origin,dir))
policy.Record(state,1,0,origin,dir)
assert(not policy.ShouldSend(state,1,.05,.12,vec(5,0,0),dir))
assert(not policy.ShouldSend(state,1,.12,.12,vec(.1,0,0),dirAt(.1)))
assert(policy.ShouldSend(state,1,.12,.12,vec(.2,0,0),dir))
assert(policy.ShouldSend(state,1,.12,.12,origin,dirAt(.5)))
assert(not policy.ShouldSend(state,1,.49,.12,origin,dir))
assert(policy.ShouldSend(state,1,.5,.12,origin,dir))
assert(policy.ShouldSend(state,2,.05,.12,origin,dir))
assert(not policy.Changed(origin,dir,origin,dir))
assert(policy.Changed(nil,nil,origin,dir))
print('M721 demand prewarm and cosmetic aim policy PASS')
