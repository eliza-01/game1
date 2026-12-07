-- Distance to the immutable closed doorway OBB, in world studs.
-- No Instance access; the grid uses a conservative horizontal envelope.
local Proximity={}
function Proximity.DistanceSquared(binding,position)
    local point=binding.openingFrame:PointToObjectSpace(position)
    local half=binding.openingSize*0.5
    local x=math.max(0,math.abs(point.X)-half.X)
    local y=math.max(0,math.abs(point.Y)-half.Y)
    local z=math.max(0,math.abs(point.Z)-half.Z)
    return x*x+y*y+z*z
end
function Proximity.EnvelopeRadius(binding,distance)
    local size=binding.openingSize
    return math.sqrt(size.X*size.X+size.Y*size.Y+size.Z*size.Z)*0.5+distance
end
return table.freeze(Proximity)
