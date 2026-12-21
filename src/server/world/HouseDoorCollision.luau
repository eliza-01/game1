-- Collision ownership for every house hinge. Authoring produces separate
-- boxes; already placed old Box doors are upgraded once in the live copy.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Core = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("world"):WaitForChild("HouseHingeCollider"))
local Collision = {}
-- Store only the exact door-owned parts whose collision this service changed.
-- Keep it across a live rebind of the same exposed door, without a Place
-- attribute or strong reference to discarded geometry.
local doorDefaults = setmetatable({}, {__mode = "k"})
function Collision.Bind(house, bindings)
    local byName, invalid = {}, {}
    for name in bindings do byName[name] = {} end
    local oldVisuals = {}
    for _, child in house:GetDescendants() do
        if not child:IsA("BasePart") then continue end
        local name = child:GetAttribute(Core.Owner)
        if name and bindings[name] then
            local reference=child:GetAttribute(Core.Closed)
            if typeof(reference)~="CFrame" then
                reference=bindings[name].frame:ToObjectSpace(child.CFrame)
                child:SetAttribute(Core.Closed,reference)
            end
            table.insert(byName[name],{part=child,closed=reference})
        end
    end
    for name, binding in bindings do
        for mesh in binding.parts do
            if mesh:GetAttribute(Core.Visual)==true then continue end
            local names=oldVisuals[mesh] or {}
            table.insert(names,name)
            oldVisuals[mesh]=names
        end
    end
    for mesh, names in oldVisuals do
        if mesh.CanCollide then
            -- Preserve the previous rigid Box shape for already placed doors.
            -- Mixed or multi-hinge assets need the inspected publication boxes.
            if #names~=1 or names[1]~="door_01_hinge_socket" or mesh.CollisionFidelity~=Enum.CollisionFidelity.Box then
                for _, name in names do invalid[name]=true end
                warn("[game1][house-hinge] republish/sync collision bounds: "..mesh:GetFullName())
                continue
            end
            local name=names[1]
            local part=Core.Create(mesh,name,mesh.CFrame,mesh.Size)
            local reference=bindings[name].frame:ToObjectSpace(part.CFrame)
            part:SetAttribute(Core.Closed,reference)
            part.Parent=mesh.Parent
            table.insert(byName[name],{part=part,closed=reference})
        end
        Core.DisableVisual(mesh)
    end
    return byName,invalid
end
function Collision.Pose(items, frame, angle)
    local rotation=frame*CFrame.Angles(0,angle,0)
    for _, item in items do
        if item.part.Parent then item.part.CFrame=rotation*item.closed end
    end
end
function Collision.Suspend(items)
    local snapshot={}
    for _, item in items do
        if item.part.Parent then
            snapshot[item.part]=item.part.CanCollide
            item.part.CanCollide=false
        end
    end
    return snapshot
end
function Collision.Restore(snapshot)
    for part, wasCollidable in snapshot do
        if part.Parent then part.CanCollide=wasCollidable end
    end
end
function Collision.SetDoorPassable(items, passable)
    for _, item in items do
        local part = item.part
        if not part.Parent then continue end
        local authored = doorDefaults[part]
        if passable then
            if authored == nil then doorDefaults[part] = part.CanCollide end
            part.CanCollide = false
        elseif authored ~= nil then
            part.CanCollide = authored
            doorDefaults[part] = nil
        end
    end
end
return table.freeze(Collision)
