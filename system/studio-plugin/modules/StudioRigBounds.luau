-- Authoring support bounds in WORLD axes, independent of Model/part pivots.
local StudioRigBounds = {}

function StudioRigBounds.World(visual: Model, visibleOnly: boolean?): (CFrame?, Vector3?)
    local low = Vector3.new(math.huge, math.huge, math.huge)
    local high = Vector3.new(-math.huge, -math.huge, -math.huge)
    local found = false
    for _, part in visual:GetDescendants() do
        if not part:IsA("BasePart") or part.Name == "RootPart" or part.Name == "RootCollider"
            or (visibleOnly and part.Transparency >= 1) then
            continue
        end
        found = true
        local transform = part.CFrame
        local half = part.Size * 0.5
        local x, y, z = transform.RightVector, transform.UpVector, transform.LookVector
        -- Project local half-extents into the world axes (equivalent to eight corners).
        local edge = Vector3.new(
            math.abs(x.X) * half.X + math.abs(y.X) * half.Y + math.abs(z.X) * half.Z,
            math.abs(x.Y) * half.X + math.abs(y.Y) * half.Y + math.abs(z.Y) * half.Z,
            math.abs(x.Z) * half.X + math.abs(y.Z) * half.Y + math.abs(z.Z) * half.Z
        )
        local minimum, maximum = transform.Position - edge, transform.Position + edge
        low = Vector3.new(math.min(low.X, minimum.X), math.min(low.Y, minimum.Y), math.min(low.Z, minimum.Z))
        high = Vector3.new(math.max(high.X, maximum.X), math.max(high.Y, maximum.Y), math.max(high.Z, maximum.Z))
    end
    if not found then return nil, nil end
    return CFrame.new((low + high) * 0.5), high - low
end

return table.freeze(StudioRigBounds)
