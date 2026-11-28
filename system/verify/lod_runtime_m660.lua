local Gate=dofile('src/client/world/LodObservationGate.luau')
local Index=dofile('src/client/world/StaticPlacementIndex.luau')
local Candidates=dofile('src/client/world/LocationLodCandidates.luau')
local State=dofile('src/client/world/LodLocalState.luau')
local Queue=dofile('src/client/world/LodTransitionQueue.luau')
local function v(x,y,z) return {X=x,Y=y or 0,Z=z or 0} end
local root={}
local gate=Gate.new({intervalSeconds=.5,movementStuds=2},64)
local ok,forced,skip=gate:Check(root,v(0),0,0); assert(ok and forced)
local skips=0
for i=1,120 do
    ok,forced,skip=gate:Check(root,v(0),i*.5,0)
    assert(not ok and not forced); if skip then skips=skips+1 end
end
assert(skips==120)
assert(not gate:Check(root,v(1),60.5,0))
assert(not gate:Check(root,v(2),60.6,0))
assert(gate:Check(root,v(2),61,0))
assert(not gate:Check(root,v(3),61.5,0))
assert(gate:Check(root,v(4),62,0))
ok,forced=gate:Check(root,v(5),62.1,1); assert(ok and forced)
ok,forced=gate:Check(root,v(100),62.2,1); assert(ok and forced)
assert(not gate:Check(nil,nil,62.3,nil)); ok,forced=gate:Check(root,v(100),62.4,1); assert(ok and forced)
ok,forced=gate:Check({},v(100),62.41,1); assert(ok and forced)
local custom=Gate.new({intervalSeconds=1.25,movementStuds=5},64)
assert(custom:Check(root,v(0),0,0)); assert(not custom:Check(root,v(5),1,0)); assert(custom:Check(root,v(5),1.25,0))
local zero=Gate.new({intervalSeconds=.5,movementStuds=0},64)
assert(zero:Check(root,v(0),0,0)); assert(not zero:Check(root,v(0),.5,0)); assert(zero:Check(root,v(.01),1,0))
local records={}
for i=-100,100 do records[#records+1]={pivot=v(i*7,i%3,0),distances={hide=25,hysteresis=2},actual='UNLOADED'} end
local index=Index.new(records); local calls=0
local wrapped={Query=function(_,p,padding) calls=calls+1; return index:Query(p,padding) end}
local candidates=Candidates.new(wrapped,16)
for x=0,16 do
    local list,reused=candidates:Collect(v(x))
    assert(reused==(x>0)); local seen={}
    for _,record in ipairs(list) do assert(not seen[record]); seen[record]=true end
    for _,record in ipairs(index:Query(v(x))) do assert(seen[record],'cached superset lost a candidate') end
end
assert(calls==1); candidates:Collect(v(17)); assert(calls==2)
local record=records[101]; record.desired='FULL'; candidates:Update(record)
local list=candidates:Collect(v(500),true); local found=false
for _,r in ipairs(list) do if r==record then found=true end end
assert(found,'retained old desired must be visited for unload')
record.desired='UNLOADED'; candidates:Update(record); list=candidates:Collect(v(500)); for _,r in ipairs(list) do assert(r~=record) end
local now=0; local queue=Queue.new(Candidates.SortTransitions,function() return now end)
local state=State.new(); record.desired='FULL'; record.prototypeDirty=true; record.distance=0; record.order=1
state:Update(record,queue); assert(state.cold[record] and state.retry[record]); assert(state:Take(true)[record]); assert(not next(state:Take(false)))
state:Mark(record); assert(state:Take(false)[record]); queue:Begin(v(0)); queue:Set(record,'FULL',{},{}); local function sample() end
local ordered=queue:Ordered(sample); assert(#ordered==1 and not ordered[1].aged); now=2.1; ordered=queue:Ordered(sample); assert(ordered[1].aged,'wall clock ages even without observations')
record.actual='FULL'; record.prototypeDirty=false; queue:Remove(record); state:Update(record,queue); assert(not state.cold[record] and not state.retry[record]); assert(#queue:Ordered(sample)==0)
print('M660 gate/cache/readiness/age: PASS')
