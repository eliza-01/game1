-- Client-only substitute for an accepted cast pose. The replicated equipment
-- and its original joint continue to drive the server and every other client.
local RunService = game:GetService("RunService")
local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local RigidMount = require(shared:WaitForChild("rig"):WaitForChild("RigidEquipmentMount"))
local SpatialRoot = require(shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Visibility = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorLocalVisibility"))

local Grip = {}
local SLOT_NAMES = {"EquippedWeapon", "EquippedWeaponLeft"}
local JOINT, GRIP = "Game1RigidEquipmentJoint", "Game1RigidEquipmentGrip"
local MAX_PARTS = 64

local function clearIdentity(node)
    for attribute in pairs(node:GetAttributes()) do node:SetAttribute(attribute, nil) end
    for _, tag in ipairs(node:GetTags()) do node:RemoveTag(tag) end
end

local function keepVisuals(node)
    clearIdentity(node)
    for _, child in ipairs(node:GetChildren()) do
        if child:IsA("SurfaceAppearance") or child:IsA("DataModelMesh") or child:IsA("Decal")
            or child:IsA("Texture") or child:IsA("Bone") then
            keepVisuals(child)
        else
            child:Destroy()
        end
    end
end

local function prepare(actor, source, folder)
    if not source:IsA("Model") or source:GetAttribute("Game1RigidEquipment")~=true
        or source:GetAttribute("Game1WeaponAttachment")~=true then return nil end
    local root = source.PrimaryPart
    if not root or not root:IsDescendantOf(source) then return nil end
    local joint = root:FindFirstChild(JOINT)
    if not joint or not joint:IsA("RigidConstraint") or joint:GetAttribute("Game1EquipmentKind")~="weapon" then return nil end
    local name = joint:GetAttribute("Game1AuthoredSocketName")
    if type(name)~="string" or name~=source:GetAttribute("WeaponTargetBoneName") then return nil end
    local socket = RigidMount.FindBone(actor, name)
    local parent = socket and socket.Parent
    if not parent then return nil end
    local animatedParent = parent:IsA("Bone")
    local endpoint = if animatedParent then parent else parent:FindFirstChild("Game1RigidEquipmentRootSocket")
    local grip = joint.Attachment1
    if not endpoint or joint.Attachment0~=endpoint or not grip or not grip:IsA("Attachment")
        or grip.Parent~=root or grip.Name~=GRIP or not joint.Enabled then return nil end

    local avatar = Instance.new("Model")
    avatar.Name = "CastOnlyWeaponVisual"
    avatar.Parent = folder
    local parts = {}
    local rootFrame = root.CFrame
    for _, part in ipairs(source:GetDescendants()) do
        if part:IsA("BasePart") and part.Transparency<1 then
            if #parts>=MAX_PARTS or not part.Archivable then return nil end
            local clone = part:Clone()
            if not clone then return nil end
            keepVisuals(clone)
            clone.Anchored=true; clone.CanCollide=false; clone.CanTouch=false; clone.CanQuery=false
            clone.LocalTransparencyModifier=part.LocalTransparencyModifier
            clone.Parent=avatar
            table.insert(parts,{source=part, visual=clone})
        end
    end
    if #parts==0 then return nil end
    avatar.WorldPivot=rootFrame
    -- The joint stores G*(L*R)^-1 (authored grip, bind socket, correction).
    -- Derive R*G^-1 without changing the existing constraint or offsets.
    local bindSocket=socket.CFrame
    return {source=source, root=root, joint=joint, grip=grip, endpoint=endpoint, animatedParent=animatedParent,
        socket=socket, socketParent=parent, avatar=avatar, parts=parts, bindSocket=bindSocket,
        rootFromSocket=bindSocket:Inverse()*grip.CFrame:Inverse()}
end

local function horizontalAxis(frame, sideways)
    local direction=if sideways then frame.RightVector else frame.LookVector
    local axis=Vector3.new(direction.X,0,direction.Z)
    if axis.Magnitude<.001 then
        local other=if sideways then frame.LookVector else frame.RightVector
        axis=if sideways then Vector3.new(-other.Z,0,other.X) else Vector3.new(other.Z,0,-other.X)
    end
    return axis.Unit
end

local function radians(degrees)
    return if type(degrees)=="number" and math.abs(degrees)<=180 then math.rad(degrees) else 0
end

function Grip.Play(player, actor, offsets)
    if actor~=player.Character or not actor.Parent then return nil end
    local pitch=radians(offsets and offsets.pitch)
    local yaw=radians(offsets and offsets.yaw)
    local roll=radians(offsets and offsets.roll)
    local needsFacing=pitch~=0 or roll~=0
    local facingRoot=if needsFacing then SpatialRoot.Get(player) else nil
    if needsFacing and not facingRoot then return nil end
    local yawFrame=if yaw~=0 then CFrame.fromAxisAngle(Vector3.yAxis,yaw) else nil
    local mounts = {}
    local folder = Instance.new("Folder")
    folder.Name = "LocalCastWeaponVisuals"
    local ok, ready = pcall(function()
        for _, name in ipairs(SLOT_NAMES) do
            local source = actor:FindFirstChild(name)
            if source then
                local entry = prepare(actor, source, folder)
                if not entry then return false end
                table.insert(mounts,entry)
            end
        end
        return #mounts>0
    end)
    if not ok or not ready then
        folder:Destroy()
        if not ok then warn("[game1][skills] cast weapon presentation: " .. tostring(ready)) end
        return nil
    end

    local connections = {}
    local active, stopped = false, false
    local lastPitchAxis, lastRollAxis
    local offsetFrame=yawFrame
    local function stop()
        if stopped then return end
        stopped=true
        for _, connection in ipairs(connections) do connection:Disconnect() end
        folder:Destroy()
        if active then
            for _, mount in ipairs(mounts) do
                for _, part in ipairs(mount.parts) do Visibility.Set(part.source, folder, false) end
            end
        end
    end
    local function step()
        if stopped then return end
        if player.Character~=actor or not actor.Parent or actor:GetAttribute("LifeState")~="Alive"
            or (active and folder.Parent~=workspace) then stop();return end
        if facingRoot then
            if not facingRoot.Parent then stop();return end
            local facing=facingRoot.CFrame
            local pitchAxis=if pitch~=0 then horizontalAxis(facing,true) else nil
            local rollAxis=if roll~=0 then horizontalAxis(facing,false) else nil
            if pitchAxis~=lastPitchAxis or rollAxis~=lastRollAxis then
                lastPitchAxis,lastRollAxis=pitchAxis,rollAxis
                -- Right-multiplication applies roll, then pitch, then yaw;
                -- all axes come from the original actor facing, not the hand.
                offsetFrame=yawFrame or CFrame.identity
                if pitchAxis then offsetFrame*=CFrame.fromAxisAngle(pitchAxis,pitch) end
                if rollAxis then offsetFrame*=CFrame.fromAxisAngle(rollAxis,roll) end
            end
        end
        for _, mount in ipairs(mounts) do
            if mount.source.Parent~=actor or mount.source.PrimaryPart~=mount.root or mount.joint.Parent~=mount.root
                or mount.joint.Attachment0~=mount.endpoint or mount.joint.Attachment1~=mount.grip or not mount.joint.Enabled
                or mount.grip.Parent~=mount.root or mount.socket.Parent~=mount.socketParent then
                stop();return
            end
            -- Follow the current animated hand, not a frozen world point.
            -- Only the socket's keyed rotation is cosmetic; its own animated
            -- translation must not move the grip contact away from native bind.
            local parentFrame=if mount.animatedParent then mount.endpoint.TransformedWorldCFrame else mount.endpoint.WorldCFrame
            local contact=parentFrame*mount.bindSocket
            -- Apply actor-relative offsets at the contact, never at the
            -- camera or the (possibly off-center) weapon model pivot.
            if offsetFrame then contact=CFrame.new(contact.Position)*offsetFrame*contact.Rotation end
            local frame=contact*mount.socket.Transform.Rotation*mount.rootFromSocket
            if mount.frame~=frame then mount.avatar:PivotTo(frame); mount.frame=frame end
            for _, part in ipairs(mount.parts) do
                local alpha = Visibility.Without(part.source, folder)
                if part.visual.LocalTransparencyModifier~=alpha then part.visual.LocalTransparencyModifier=alpha end
            end
        end
        if not active then
            folder.Parent=workspace
            active=true
            for _, mount in ipairs(mounts) do
                for _, part in ipairs(mount.parts) do Visibility.Set(part.source, folder, true) end
            end
        end
    end
    local function equipmentChanged(child)
        if table.find(SLOT_NAMES, child.Name) then stop() end
    end
    table.insert(connections,actor.ChildAdded:Connect(equipmentChanged))
    table.insert(connections,actor.ChildRemoved:Connect(equipmentChanged))
    for _, mount in ipairs(mounts) do
        -- A replaced or streamed-out piece invalidates the snapshot. Do not
        -- silently switch the cosmetic to the newly equipped item mid-pose.
        table.insert(connections,mount.source.DescendantAdded:Connect(stop))
        table.insert(connections,mount.source.DescendantRemoving:Connect(stop))
    end
    -- One active-only update per cast, after the Animator has evaluated its
    -- Bones and before the frame is rendered. The original is visible until then.
    table.insert(connections,RunService.PreRender:Connect(step))
    return stop
end

return table.freeze(Grip)
