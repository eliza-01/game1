-- luau system/verify/skill_cast_state.luau
local Cast = require("../../src/server/character/SkillCastState")
local now, pending, events, moves = 100, {}, {}, 0
local owner, actor = {}, {}
local current, clear = actor, true
local spec = {kind="spell",castMs=3000,cooldownMs=30000,effect={type="teleport",destination="square"}}
local home = {kind="spell",castMs=1000,cooldownMs=7000,effect={type="teleport",destination="plot"}}
local routed = {}
local casts = Cast.Create(function() return now end, function(_,fn) table.insert(pending,fn) end,
    function(id) return if id=="town_teleport" then spec elseif id=="house_teleport" then home else nil end,
    function() return current end,
    function(_,_,mode) table.insert(routed,mode); return if clear then "frame" else nil,"destination_blocked" end,
    function() moves+=1;return true end,
    function(_,packet) table.insert(events,packet) end)
local bad, reason = casts.Request(owner,"town_teleport","plot")
assert(not bad and reason=="invalid_request" and #routed==0)
assert(not casts.Request(owner,"sweet_home"))
assert(casts.Request(owner,"town_teleport"))
assert(events[1].character==actor and events[1].endsAt==103 and casts.Snapshot(owner).active.endsAt==103)
local ok,why=casts.Request(owner,"town_teleport")
assert(not ok and why=="casting")
now=103;pending[1]()
assert(moves==1 and events[2].character==actor and events[2].status=="resolved" and events[2].cooldownEndsAt==133)
ok,why=casts.Request(owner,"town_teleport")
assert(not ok and why=="cooldown")
assert(casts.Request(owner,"house_teleport"))
assert(events[#events].endsAt==104 and events[#events].destination=="plot" and routed[#routed]=="plot")
now=104;pending[2]();assert(casts.Snapshot(owner).cooldowns.house_teleport==111)
assert(casts.Snapshot(owner).cooldowns.town_teleport==133 and moves==2)
table.remove(pending,2); table.remove(events);table.remove(events)
now=134;assert(casts.Request(owner,"town_teleport"));clear=false;now=137;pending[2]()
assert(moves==2 and events[4].reason=="destination_blocked" and casts.Snapshot(owner).cooldowns.town_teleport==133)
clear=true;assert(casts.Request(owner,"town_teleport"));current={}
casts.InvalidateCharacter(owner,actor)
assert(casts.Snapshot(owner).active==nil and events[6].character==actor and events[6].reason=="character_unavailable")
assert(casts.Request(owner,"town_teleport"))
pending[3]() -- Old timer cannot cancel or resolve the new character's cast.
assert(moves==2 and casts.Snapshot(owner).active~=nil)
casts.Remove(owner)
assert(next(casts.Snapshot(owner).cooldowns)==nil)
-- Cast movement locks are independent of input and damage. Stun and lifecycle
-- invalidate only the matching action; old delayed callbacks never release a successor.
do
    local actor1, actor2 = {}, {}
    local currentActor, time, stunned, epoch = actor1, 200, false, 0
    local open, captures, packets, transfers = true, {}, {}, 0
    local locks = {}
    local c = Cast.Create(function() return time end, function(_,fn) table.insert(captures, fn) end,
        function() return spec end, function() return currentActor end,
        function() return if open then "frame" else nil, "destination_blocked" end,
        function() transfers += 1; return true end,
        function(_,packet) table.insert(packets,packet) end,
        function() return stunned, epoch end,
        function(_,model,id)
            assert(locks[model] == nil)
            locks[model] = id
            return function()
                assert(locks[model] == id)
                locks[model] = nil
            end
        end)
    assert(c.Request(owner,"town_teleport") and locks[actor1] ~= nil)
    -- Input/ordinary damage are not cast cancellation inputs.
    local first = locks[actor1]
    c.CheckStun(owner,actor1)
    assert(locks[actor1] == first)
    epoch += 1 -- The stun may already be over when the signal runs.
    c.CheckStun(owner,actor1)
    assert(locks[actor1] == nil and c.Snapshot(owner).active == nil)
    assert(packets[#packets].reason == "stunned" and next(c.Snapshot(owner).cooldowns) == nil)
    stunned = true
    local accepted,reason = c.Request(owner,"town_teleport")
    assert(not accepted and reason=="stunned" and next(locks)==nil)
    stunned = false
    assert(c.Request(owner,"town_teleport"))
    local second = locks[actor1]
    captures[1]()
    assert(locks[actor1] == second and transfers==0)
    currentActor = actor2
    c.InvalidateCharacter(owner, actor1)
    assert(locks[actor1] == nil)
    assert(c.Request(owner,"town_teleport"))
    captures[2]()
    assert(locks[actor2] ~= nil and transfers==0)
    c.CheckStun(owner, actor1)
    assert(locks[actor2] ~= nil)
    open = false
    captures[3]()
    assert(locks[actor2] == nil and transfers==0 and packets[#packets].reason=="destination_blocked")
    open = true
    assert(c.Request(owner,"town_teleport"))
    time += 3
    captures[4]()
    assert(locks[actor2] == nil and transfers==1 and packets[#packets].cooldownEndsAt==time+30)
    time += 31
    assert(c.Request(owner,"town_teleport") and locks[actor2] ~= nil)
    c.Remove(owner)
    assert(next(locks)==nil and next(c.Snapshot(owner).cooldowns)==nil)
    captures[5]()
    assert(transfers == 1)
end
print("skill cast state: ok")
