-- A quality is per caught stack, never a property of the species template.
local Species=require(script.Parent.FishSpecies)
local Profile=require(script.Parent.FishingProfile)
local Quality={}
function Quality.Valid(item,stars)
    return type(item)=="table" and item.kind=="material" and item.subtype=="raw"
        and type(stars)=="number" and stars>=1 and stars<=5 and stars%1==0
        and Species.Get(item.slug)~=nil
end
function Quality.Roll(random)
    local total=0
    for i=1,5 do total+=Profile["Quality"..i.."Weight"] end
    local roll=random:NextNumber(0,total)
    local last=1
    for i=1,5 do
        local weight=Profile["Quality"..i.."Weight"]
        if weight>0 then last=i end
        roll-=weight
        if roll<0 then return i end
    end
    return last
end
return table.freeze(Quality)
