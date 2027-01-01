--!strict
-- The root frame points into the destination (negative local Z).
local Policy = {}
Policy.OpenDistance = 12
Policy.CloseDistance = 18
Policy.SampleSeconds = 0.1

function Policy.Eligible(level: any, minimum: number): boolean
    return type(level) == "number" and level >= minimum and level < math.huge
end

function Policy.FromInside(point): boolean
    return point.Z < 0
end

function Policy.CanEnter(point, level: any, minimum: number, outbound: boolean?, clearance: number?): boolean
    -- A low-level player already exiting retains the pass until their full
    -- collision body clears the hub face; inward crossings still reject.
    return Policy.FromInside(point) or Policy.Eligible(level, minimum)
        or (outbound == true and point.Z <= (clearance or 0))
end

-- Segment-plane intersection catches a fast character crossing between samples.
-- Positive local Z is the hub side, negative is the farming side.
function Policy.CrossesInward(previous, current, halfX: number, halfY: number): boolean
    if previous.Z < 0 or current.Z >= 0 then return false end
    local dz = previous.Z - current.Z
    if dz <= 0 then return false end
    local t = previous.Z / dz
    local x = previous.X + (current.X - previous.X) * t
    local y = previous.Y + (current.Y - previous.Y) * t
    return math.abs(x) <= halfX and math.abs(y) <= halfY
end

function Policy.Duration(fraction: number, destination: number, distance: number, speed: number): number
    return math.abs(destination - fraction) * distance / speed
end

return table.freeze(Policy)
