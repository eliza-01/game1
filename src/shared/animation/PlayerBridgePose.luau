-- One bridge correction, no per-bone copy. Shared by Edit validation and
-- the eventual player presentation owner. Curves are normalized-phase rotations.
local Pose = {}
function Pose.Sample(values, intervals, phase)
    local scaled = math.clamp(phase, 0, 1) * intervals
    local index = math.min(math.floor(scaled), intervals - 1)
    return values[index + 1]:Lerp(values[index + 2], scaled - index).Rotation
end
function Pose.Apply(bridge, host, attackHostRotation, baseLocalRotation, weight)
    local parent = bridge.Parent
    local parentWorld = if parent:IsA("Bone") then parent.TransformedWorldCFrame else parent.CFrame
    local world = bridge.TransformedWorldCFrame
    local current = bridge.Transform
    local effectiveBase = parentWorld:ToObjectSpace(world) * current:Inverse()
    local desiredWorld = (host.CFrame * attackHostRotation).Rotation
    local attackLocal = (effectiveBase.Rotation:Inverse() * parentWorld.Rotation:Inverse() * desiredWorld).Rotation
    -- Native interpolation already owns translation. Only correct orientation
    -- using the SAME entry/exit weight evaluated by Animator.
    bridge.Transform = CFrame.new(current.Position) * baseLocalRotation:Lerp(attackLocal, math.clamp(weight, 0, 1))
end
return table.freeze(Pose)
