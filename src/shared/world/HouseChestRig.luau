--!strict
-- Internal bones of the published chest, not House interaction sockets.
-- Roblox FBX import can copy a skeleton into each weighted MeshPart. Animate
-- every coincident hinge; never pick a single arbitrary mesh's Bone.
local Rig = {}
Rig.HingeName = "chest_01_hinge_socket"
Rig.LockName = "chest_01_padlock_socket"
Rig.Tag = "Game1MountedHouseChest"
Rig.Transition = "Game1ChestTransition"

export type Joint = {bone: Bone, axis: Vector3}
export type Binding = {joints: {Joint}, lock: Attachment}

local function partOf(item: Instance): BasePart?
    local node: Instance? = item.Parent
    while node do
        if node:IsA("BasePart") then return node end
        node = node.Parent
    end
    return nil
end

local function sameHead(a: CFrame, b: CFrame): boolean
    return (a.Position - b.Position).Magnitude <= 0.01
end

local function sameFrame(a: CFrame, b: CFrame): boolean
    return sameHead(a,b) and a.LookVector:Dot(b.LookVector) >= 0.999 and a.UpVector:Dot(b.UpVector) >= 0.999
end

function Rig.Bind(model: Model): (Binding?, string?)
    if not model.PrimaryPart then return nil, "missing carrier pivot" end
    local joints: {Joint} = {}
    local lock: Attachment? = nil
    local hingeFrame: CFrame? = nil
    local lockParts: {[BasePart]: boolean} = {}
    local hingeParts: {[BasePart]: boolean} = {}
    -- Chest origin convention: +X is the lid's horizontal hinge axis.
    -- Convert the same axis into each imported Bone's local rest frame;
    -- the Bone itself may point upwards and have arbitrary roll.
    local widthAxis = model:GetPivot().RightVector
    for _, item in model:GetDescendants() do
        if item.Name == Rig.HingeName then
            if not item:IsA("Bone") then return nil, "hinge is not a Bone" end
            local part = partOf(item)
            if not part or hingeParts[part] then return nil, "duplicate hinge in one mesh" end
            hingeParts[part] = true
            local frame = item.WorldCFrame
            if hingeFrame and not sameHead(hingeFrame, frame) then return nil, "hinge copies disagree" end
            hingeFrame = frame
            table.insert(joints, {bone = item, axis = frame:VectorToObjectSpace(widthAxis)})
        elseif item.Name == Rig.LockName then
            if not item:IsA("Attachment") then return nil, "padlock mount is not an Attachment" end
            local part = partOf(item)
            if not part or lockParts[part] then return nil, "duplicate padlock in one mesh" end
            lockParts[part] = true
            if lock and not sameFrame(lock.WorldCFrame, item.WorldCFrame) then return nil, "padlock copies disagree" end
            if not lock or part == model.PrimaryPart then lock = item end
        end
    end
    if #joints == 0 then return nil, "missing " .. Rig.HingeName end
    if not lock then return nil, "missing " .. Rig.LockName end
    return {joints = joints, lock = lock}, nil
end

function Rig.Apply(binding: Binding, angle: number)
    for _, joint in binding.joints do
        if joint.bone.Parent then
            joint.bone.Transform = CFrame.fromAxisAngle(joint.axis, angle)
        end
    end
end

-- A single signed server timestamp encodes both direction and start time.
-- Zero means closed. No ordering race between replicated open/time attributes.
function Rig.Fraction(transition: number, now: number, openSeconds: number, closeSeconds: number): (number, boolean)
    if transition == 0 then return 0, false end
    local opening = transition > 0
    local duration = if opening then openSeconds else closeSeconds
    local t = math.clamp((now - math.abs(transition)) / duration, 0, 1)
    local smooth = t * t * (3 - 2 * t)
    return (if opening then smooth else 1 - smooth), t < 1
end

return table.freeze(Rig)
