-- Local-only hand prop for Sweet Home; never changes the equipped model or joint.
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Mount = require(Shared:WaitForChild("rig"):WaitForChild("RigidEquipmentMount"))
local Visibility = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorLocalVisibility"))
local Sword = {}
local SLOT_NAMES = {"EquippedWeapon", "EquippedWeaponLeft"}
function Sword.Play(player, actor, source, color, rotation)
    if actor ~= player.Character or not actor.Parent or not source or not source:IsA("Model") then return nil end
    local socket = Mount.FindBone(actor, "weapon_grip_r")
    local grip = source:GetAttribute("GripFromPivot")
    if not socket or not socket.Parent or typeof(grip) ~= "CFrame" then return nil end
    local avatar = source:Clone()
    if not avatar then return nil end
    local count = 0
    for _, part in ipairs(avatar:GetChildren()) do
        if part:IsA("BasePart") then part.Color = color; count += 1 end
    end
    if count == 0 then avatar:Destroy(); return nil end
    avatar.Name = "LocalSweetHomeSword"
    -- Source parts are in model-local coordinates. Explicitly establish the
    -- local pivot (WorldPivot is not replicated) before first placement.
    avatar.WorldPivot = CFrame.identity
    -- Conjugate model-local rotation into the grip basis. The grip contact
    -- stays fixed as the authored prop turns on X/Y/Z.
    local localAngles = CFrame.Angles(math.rad(rotation.rotationXDeg), math.rad(rotation.rotationYDeg),
        math.rad(rotation.rotationZDeg))
    local pivotFromRotatedGrip = grip.Rotation:Inverse() * localAngles * grip.Rotation * grip:Inverse()
    local socketParent = socket.Parent
    local function pose()
        return Mount.SocketFrame(socket, "weapon", true) * pivotFromRotatedGrip
    end
    local last = pose()
    avatar:PivotTo(last)
    avatar.Parent = workspace

    local hidden, watchers, connections = {}, {}, {}
    local stopped = false
    local function hide(part, model)
        if part:IsA("BasePart") and not hidden[part] then
            hidden[part] = model
            Visibility.Set(part, avatar, true)
        end
    end
    local function unhide(part)
        if not hidden[part] then return end
        hidden[part] = nil
        Visibility.Set(part, avatar, false)
    end
    local function watch(model)
        if not table.find(SLOT_NAMES, model.Name) or not model:IsA("Model") or watchers[model]
            or model:GetAttribute("Game1WeaponAttachment") ~= true then return end
        watchers[model] = {
            model.DescendantAdded:Connect(function(part) hide(part, model) end),
            model.DescendantRemoving:Connect(unhide),
        }
        for _, part in ipairs(model:GetDescendants()) do hide(part, model) end
    end
    local function unwatch(model)
        local links = watchers[model]
        if not links then return end
        watchers[model] = nil
        for _, link in ipairs(links) do link:Disconnect() end
        for part, owner in pairs(hidden) do if owner == model then unhide(part) end end
    end
    local function stop()
        if stopped then return end
        stopped = true
        for _, link in ipairs(connections) do link:Disconnect() end
        for model in pairs(watchers) do unwatch(model) end
        avatar:Destroy()
    end
    for _, name in ipairs(SLOT_NAMES) do
        local model = actor:FindFirstChild(name)
        if model then watch(model) end
    end
    table.insert(connections, actor.ChildAdded:Connect(watch))
    table.insert(connections, actor.ChildRemoved:Connect(unwatch))
    table.insert(connections, RunService.PreRender:Connect(function()
        if player.Character ~= actor or not actor.Parent or actor:GetAttribute("LifeState") ~= "Alive"
            or socket.Parent ~= socketParent or not socket:IsDescendantOf(actor) or avatar.Parent ~= workspace then stop(); return end
        local frame = pose()
        if frame ~= last then avatar:PivotTo(frame); last = frame end
    end))
    return stop
end

return table.freeze(Sword)
