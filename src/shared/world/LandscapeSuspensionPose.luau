-- Deterministic anchored pendulum rest pose, shared by Runtime and Fire Tuner.
-- No physics, scheduling or editor dependencies.
local Pose = {}
local DOWN = -Vector3.yAxis

-- Shortest rotation aligning a direction with gravity. For an inverted
-- lantern choose a stable horizontal axis rather than a zero cross product.
local function alignToGravity(vector)
    if vector.Magnitude < 0.015 then return CFrame.identity end
    local direction = vector.Unit
    local cosine = math.clamp(direction:Dot(DOWN), -1, 1)
    if cosine >= 0.99999 then return CFrame.identity end
    local axis = direction:Cross(DOWN)
    if axis.Magnitude < 0.001 then axis = Vector3.xAxis end
    return CFrame.fromAxisAngle(axis.Unit, math.acos(cosine))
end

local function rotateAround(point, rotation)
    return CFrame.new(point) * rotation * CFrame.new(-point)
end

local function gravityPose(model, anchor, pivot)
    -- First make the rope vertical. Then align the approximate visual centre
    -- of mass beneath the ORIGINAL rig pivot, without changing PivotOffset.
    local rope = rotateAround(anchor, alignToGravity(pivot.Position - anchor))
    local hanging = rope * pivot
    local visual = model:FindFirstChild("LandscapeSwayTarget")
    if visual and visual:IsA("BasePart") then
        local centre = rope:PointToWorldSpace(visual.Position)
        hanging = rotateAround(hanging.Position, alignToGravity(centre - hanging.Position)) * hanging
    end
    return hanging
end

local function lineFrame(anchor, target)
    local delta = target - anchor
    if delta.Magnitude <= 0.01 then return nil end
    local direction = delta.Unit
    local reference = Vector3.yAxis
    if math.abs(direction:Dot(Vector3.yAxis)) > 0.94 then reference = Vector3.xAxis end
    local back = direction:Cross(reference).Unit
    return CFrame.fromMatrix((anchor + target) * 0.5, direction, back:Cross(direction).Unit, back), delta.Magnitude
end

local function positionLine(model, anchor, target)
    local line = model:FindFirstChild("LandscapeAttachmentLine")
    if not line or not line:IsA("Part") or line:GetAttribute("Game1LandscapeAttachment") ~= true then return end
    local frame, length = lineFrame(anchor, target)
    if not frame then return end
    line.Size = Vector3.new(length, line.Size.Y, line.Size.Z)
    line.CFrame = frame
end

Pose.GravityPose = gravityPose
Pose.RotateAround = rotateAround
Pose.LineFrame = lineFrame
Pose.PositionLine = positionLine
return table.freeze(Pose)
