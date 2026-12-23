-- Bounded, contiguous water segment. Never jump across the first dry sample.
local Policy={}
local STEP=.5
local SHORE_MARGIN=1.5
function Policy.Select(entryDistance,desiredDistance,entry,probe,reachable)
    local target=math.max(entryDistance,desiredDistance)
    local samples={{distance=entryDistance,point=entry}}
    local distance=entryDistance
    local bank=false
    while distance<target+SHORE_MARGIN do
        local nextDistance=math.min(distance+STEP,if distance<target then target else target+SHORE_MARGIN)
        local point=probe(nextDistance,samples[#samples].point)
        if not point then bank=true;break end
        distance=nextDistance
        table.insert(samples,{distance=distance,point=point})
    end
    local limit=target
    if bank then
        local width=distance-entryDistance
        -- For a very narrow pond, use the middle of the measured water instead.
        limit=math.min(target,if width<2*SHORE_MARGIN then entryDistance+width/2 else distance-SHORE_MARGIN)
    end
    for i=#samples,1,-1 do
        local sample=samples[i]
        if sample.distance<=limit+.001 and reachable(sample.point) then return sample.point end
    end
    return nil
end
return table.freeze(Policy)
