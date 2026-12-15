--!strict
-- Bone.Transform is local-only. Replicated server timestamps are sufficient
-- for all clients, including late join and native streaming back in.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Rig = require(Shared:WaitForChild("world"):WaitForChild("HouseChestRig"))
local Settings = require(Shared:WaitForChild("GameOptionsRegistry")).assetMechanics.chest_01
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Controller = {}
local angle = math.rad(Settings.openDegrees) * (if Settings.reverse then -1 else 1)
type Entry = {binding: Rig.Binding?, connections: {RBXScriptConnection}, pending: boolean}
local entries: {[Model]: Entry} = {}
local active: {[Model]: Entry} = {}
local frameConnection: RBXScriptConnection? = nil
local started = false

local function stopIfIdle()
    if frameConnection and not next(active) then
        frameConnection:Disconnect()
        frameConnection = nil
    end
end

local function pose(model: Model, entry: Entry, now: number): boolean
    local binding = entry.binding
    if not binding or not model:IsDescendantOf(Workspace) then return false end
    local transition = model:GetAttribute(Rig.Transition)
    if typeof(transition) ~= "number" then transition = 0 end
    local fraction, moving = Rig.Fraction(transition, now, Settings.openSeconds, Settings.closeSeconds)
    Rig.Apply(binding, angle * fraction)
    return moving
end

local function ensureRunning()
    if frameConnection or not next(active) then return end
    local accumulated = 0
    frameConnection = RunService.RenderStepped:Connect(PerformanceProbe.Wrap("World.Chest", function(dt)
        accumulated += dt
        if accumulated < 1/30 then return end
        accumulated %= 1/30
        local now = Workspace:GetServerTimeNow()
        for model, entry in active do
            if not pose(model, entry, now) then active[model] = nil end
        end
        stopIfIdle()
    end))
end

local function refresh(model: Model, entry: Entry)
    if entries[model] ~= entry then return end
    active[model] = if pose(model, entry, Workspace:GetServerTimeNow()) then entry else nil
    ensureRunning()
    stopIfIdle()
end

local function rebind(model: Model, entry: Entry)
    if entry.pending then return end
    entry.pending = true
    task.defer(function()
        if entries[model] ~= entry then return end
        entry.pending = false
        entry.binding = Rig.Bind(model)
        refresh(model, entry)
    end)
end

local function remove(instance: Instance)
    if not instance:IsA("Model") then return end
    local entry = entries[instance]
    if not entry then return end
    entries[instance], active[instance] = nil, nil
    for _, connection in entry.connections do connection:Disconnect() end
    if entry.binding then Rig.Apply(entry.binding, 0) end
    stopIfIdle()
end

local function add(instance: Instance)
    if not instance:IsA("Model") or entries[instance] then return end
    local model = instance
    local entry: Entry = {binding = nil, connections = {}, pending = false}
    entries[model] = entry
    local function topology(child: Instance)
        if child.Name == Rig.HingeName or child.Name == Rig.LockName then rebind(model, entry) end
    end
    table.insert(entry.connections, model.DescendantAdded:Connect(topology))
    table.insert(entry.connections, model.DescendantRemoving:Connect(topology))
    table.insert(entry.connections, model:GetPropertyChangedSignal("PrimaryPart"):Connect(function() rebind(model, entry) end))
    table.insert(entry.connections, model:GetAttributeChangedSignal(Rig.Transition):Connect(function() refresh(model, entry) end))
    rebind(model, entry)
end

function Controller.Start()
    if started then return end
    started = true
    CollectionService:GetInstanceAddedSignal(Rig.Tag):Connect(add)
    CollectionService:GetInstanceRemovedSignal(Rig.Tag):Connect(remove)
    for _, model in CollectionService:GetTagged(Rig.Tag) do add(model) end
end

return table.freeze(Controller)
