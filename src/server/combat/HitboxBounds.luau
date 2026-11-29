-- Shared bounds math for captured component union and Studio oracle.
local Bounds = {}
local MIN_BOX_AXIS = 0.05
function Bounds.New(): any
    return {
        minimum = Vector3.new(math.huge, math.huge, math.huge),
        maximum = Vector3.new(-math.huge, -math.huge, -math.huge),
        count = 0,
    }
end

function Bounds.Grow(bounds: any, point: Vector3)
    bounds.minimum = Vector3.new(
        math.min(bounds.minimum.X, point.X),
        math.min(bounds.minimum.Y, point.Y),
        math.min(bounds.minimum.Z, point.Z)
    )
    bounds.maximum = Vector3.new(
        math.max(bounds.maximum.X, point.X),
        math.max(bounds.maximum.Y, point.Y),
        math.max(bounds.maximum.Z, point.Z)
    )
    bounds.count += 1
end

function Bounds.Box(bounds: any, padding: number): (CFrame?, Vector3?)
    if bounds.count <= 0 then
        return nil, nil
    end
    local center = (bounds.minimum + bounds.maximum) * 0.5
    local rawSize = bounds.maximum - bounds.minimum
    local size = Vector3.new(
        math.max(MIN_BOX_AXIS, rawSize.X + padding * 2),
        math.max(MIN_BOX_AXIS, rawSize.Y + padding * 2),
        math.max(MIN_BOX_AXIS, rawSize.Z + padding * 2)
    )
    return CFrame.new(center), size
end

return table.freeze(Bounds)
