-- One active-only pose scheduler for house doors, shutters and mounted chests.
-- Server timestamps also restore correct poses after streaming or late join.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Hinge = require(Shared:WaitForChild("world"):WaitForChild("HouseHingeRig"))
local Chest = require(Shared:WaitForChild("world"):WaitForChild("HouseChestRig"))
local Settings = require(Shared:WaitForChild("GameOptionsRegistry")).assetMechanics.chest_01
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Controller = {}
local entries, active = {}, {}
local frameConnection = nil
local started = false

local function stopIfIdle()
    if frameConnection and not next(active) then
        frameConnection:Disconnect()
        frameConnection = nil
    end
end
local function pose(model, name, joint, now)
    if not model:IsDescendantOf(Workspace) then return false end
    local transition = joint.source:GetAttribute(joint.attribute)
    if typeof(transition) ~= "number" then transition = 0 end
    local fraction, moving = Hinge.Fraction(transition, now, joint.openSeconds, joint.closeSeconds)
    Hinge.Apply(joint.binding, joint.angle * fraction)
    return moving
end
local function ensureRunning()
    if frameConnection or not next(active) then return end
    local accumulated = 0
    frameConnection = RunService.RenderStepped:Connect(PerformanceProbe.Wrap("World.Hinges", function(dt)
        accumulated += dt
        if accumulated < 1/30 then return end
        accumulated %= 1/30
        local now = Workspace:GetServerTimeNow()
        for model, joints in active do
            for name, joint in joints do
                if not pose(model, name, joint, now) then joints[name] = nil end
            end
            if not next(joints) then active[model] = nil end
        end
        stopIfIdle()
    end))
end
local function refresh(model, entry, attribute)
    if entries[model] ~= entry then return end
    local now = Workspace:GetServerTimeNow()
    local moving = active[model] or {}
    for name, joint in entry.joints do
        if attribute and joint.attribute ~= attribute then continue end
        moving[name] = if pose(model, name, joint, now) then joint else nil
    end
    active[model] = if next(moving) then moving else nil
    ensureRunning()
    stopIfIdle()
end
local function bind(model, entry)
    active[model] = nil
    local source = entry.source
    local joints = {}
    if entry.chest then
        local binding = Chest.Bind(model)
        if binding then
            joints[Chest.HingeName] = {binding=binding, source=source, attribute=Chest.Transition,
                angle=math.rad(Settings.openDegrees) * (if Settings.reverse then -1 else 1),
                openSeconds=Settings.openSeconds, closeSeconds=Settings.closeSeconds}
        end
    else
        for name, binding in Hinge.BindHouse(model) do
            local angle, seconds = Hinge.Settings(source,name)
            joints[name] = {binding=binding,source=source,attribute=Hinge.Attribute(name),angle=angle,
                openSeconds=seconds,closeSeconds=seconds}
        end
    end
    for name, previous in entry.joints do
        if not joints[name] then Hinge.Apply(previous.binding,0) end
    end
    entry.joints = joints
    refresh(model,entry)
end
local function rebind(model, entry)
    if entry.pending then return end
    entry.pending = true
    task.defer(function()
        if entries[model] ~= entry then return end
        entry.pending = false
        bind(model,entry)
    end)
end
local function remove(instance)
    local entry = entries[instance]
    if not entry then return end
    entries[instance], active[instance] = nil, nil
    for _, connection in entry.connections do connection:Disconnect() end
    for _, joint in entry.joints do Hinge.Apply(joint.binding,0) end
    stopIfIdle()
end
local function watchTransitions(instance, entry)
    if entry.chest then
        table.insert(entry.connections, entry.source:GetAttributeChangedSignal(Chest.Transition):Connect(function()
            refresh(instance,entry,Chest.Transition)
        end))
    else
        table.insert(entry.connections, entry.source.AttributeChanged:Connect(function(attribute)
            if attribute:sub(1,#"Game1HingeTransition_") == "Game1HingeTransition_" then refresh(instance,entry,attribute) end
        end))
    end
end
function Controller.AttachVisual(part, house)
    if entries[part] then return end
    local entry = {joints={}, connections={}, source=house}
    entries[part] = entry
    watchTransitions(part,entry)
    bind(part,entry)
end
Controller.DetachVisual = remove

local function add(instance, chest)
    if not instance:IsA("Model") or entries[instance] then return end
    local model = instance
    local entry = {joints={}, connections={}, pending=false, chest=chest, source=model}
    entries[model] = entry
    local function topology(child)
        if (chest and (child.Name == Chest.HingeName or child.Name == Chest.LockName))
            or (not chest and Hinge.IsHouseHinge(child.Name)) then
            rebind(model,entry)
        end
    end
    table.insert(entry.connections, model.DescendantAdded:Connect(topology))
    table.insert(entry.connections, model.DescendantRemoving:Connect(topology))
    table.insert(entry.connections, model:GetPropertyChangedSignal("PrimaryPart"):Connect(function() rebind(model,entry) end))
    watchTransitions(model,entry)
    rebind(model,entry)
end
function Controller.Start()
    if started then return end
    started = true
    for _, tag in {Chest.Tag,Hinge.Tag} do
        local isChest = tag == Chest.Tag
        CollectionService:GetInstanceAddedSignal(tag):Connect(function(model) add(model,isChest) end)
        CollectionService:GetInstanceRemovedSignal(tag):Connect(remove)
        for _, model in CollectionService:GetTagged(tag) do add(model,isChest) end
    end
end
return table.freeze(Controller)
