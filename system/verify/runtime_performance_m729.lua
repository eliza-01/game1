-- Actual cadence and retention modules, deterministic wall-clock/pose doubles.
table.freeze=function(t) return t end
local base=arg[1]
local Cadence=dofile(base..'/src/client/character/animation/FaceCadence.luau')
local Policy=dofile(base..'/src/shared/character/CharacterLodPolicy.luau')
local Retention=dofile(base..'/src/client/actor/MnpcCacheRetention.luau')
local function simulate(distance,own)
    local count,pose,reset=0,0,0
    local s={presenter={FollowPose=function() pose=pose+1 end,Reset=function() reset=reset+1 end,UpdateExpression=function() end}}
    local function step()
        Cadence.Step(s,1/60,own,true,function() return distance end,function(_,dt) assert(dt<=.25); count=count+1; pose=pose+1 end,function(d,own) return Policy.Interval(Policy.Defaults,d,own) end)
    end
    for i=1,600 do step() end
    assert(pose==600)
    return count,reset,function(d) distance=d; step(); return s end
end
assert(simulate(100,true)==600)
assert(simulate(10,false)==600)
local mid=simulate(25,false); assert(mid>=120 and mid<=150)
local low=simulate(45,false); assert(low>=40 and low<=50)
local far,reset,wake=simulate(100,false); assert(far==0 and reset==1)
local s=wake(10); for i=1,16 do s=wake(10) end; assert(s.interval==0)
local records={}; for i=1,30 do records[string.format('%02d',i)]={lastUsed=i} end
local removed=Retention.Expired(records,{['01']=true},40,90,24)
assert(#removed==5 and removed[1]=='02' and removed[5]=='06')
removed=Retention.Expired(records,{['01']=true},200,90,24)
assert(#removed==29); for _,key in ipairs(removed) do assert(key~='01') end
print('M729 cadence: '..mid..' mid / '..low..' far evaluations per 600 frames; pose follow unchanged; TTL/LRU pins passed')
