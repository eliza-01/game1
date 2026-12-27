-- One rigid skin pose contract for chests, doors and shutters. Bone.Transform
-- is local-only; signed server time is the single replicated animation input.
local Contract = require(script.Parent:WaitForChild("HouseSocketContract"))
local Registry = require(script.Parent:WaitForChild("SocketVolumeRegistry"))
local Collision = require(script.Parent:WaitForChild("HouseHingeCollider"))
local Rig = {}
Rig.Tag = "Game1HouseHinges"
Rig.Door = "door_01_hinge_socket"
function Rig.IsHouseHinge(name)
    return name == Rig.Door or Contract.IsShutter(name)
end
function Rig.Attribute(name)
    return "Game1HingeTransition_" .. name
end
function Rig.Settings(house, name)
    local slug = house:GetAttribute("Game1RealEstateSlug")
    local row = slug and Registry.real_estate[slug]
    local socket = row and row.sockets[name]
    local motion = socket and socket.motion
    -- The authored L2 window hinges originally opened inward at +90/-90.
    -- Reverse those directions for outward-opening shutters; retain the
    -- existing door default and respect signed per-socket authoring overrides.
    local degrees = if name == Rig.Door then 90 elseif name:match("_01_socket$") then -135 else 135
    local duration = 0.42
    if motion and Contract.IsShutter(name) then
        degrees, duration = motion.openDegrees, motion.seconds
    end
    return math.rad(degrees), duration
end
function Rig.BindHouse(house, includeCarriers)
    local bindings, invalid = {}, {}
    for _, bone in house:GetDescendants() do
        if not bone:IsA("Bone") or not Rig.IsHouseHinge(bone.Name) then continue end
        local part = bone.Parent
        if not part or part:GetAttribute("Game1HouseRigCarrier") == true then continue end
        if not part:IsA("MeshPart")
            and not (includeCarriers and part:IsA("Part") and part:GetAttribute(Collision.Visual) == true) then continue end
        local name, frame = bone.Name, bone.WorldCFrame
        local binding = bindings[name]
        if not binding then
            binding = {frame=frame, joints={}, parts={}}
            bindings[name] = binding
        end
        if binding.parts[part] or (frame.Position-binding.frame.Position).Magnitude > 0.01
            or frame.UpVector:Dot(binding.frame.UpVector) < 0.999 then
            invalid[name] = true
        else
            binding.parts[part] = true
            table.insert(binding.joints,{bone=bone,axis=frame:VectorToObjectSpace(binding.frame.UpVector)})
        end
    end
    for name in invalid do bindings[name] = nil end
    return bindings
end
function Rig.Apply(binding, angle)
    for _, joint in binding.joints do
        if joint.bone.Parent then
            joint.bone.Transform = CFrame.fromAxisAngle(joint.axis, angle)
        end
    end
end
function Rig.Fraction(transition, now, openSeconds, closeSeconds)
    if transition == 0 then return 0, false end
    local opening = transition > 0
    local duration = if opening then openSeconds else closeSeconds
    local t = math.clamp((now - math.abs(transition)) / duration, 0, 1)
    local smooth = t * t * (3 - 2 * t)
    return (if opening then smooth else 1 - smooth), t < 1
end
return table.freeze(Rig)
