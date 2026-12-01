-- Local presentation of registered Windmill 02 placements. Spatial admission
-- uses the shared world effect index; only visible rotors and transitioning
-- doors enter the bounded visual tick. The server still owns door state.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Options = require(Shared:WaitForChild("GameOptionsRegistry"))
local Rotor = require(script.Parent:WaitForChild("WindmillRotorVisual"))
local Door = require(script.Parent:WaitForChild("WindmillDoorVisual"))
local Distances = require(script.Parent:WaitForChild("WorldEffectDistances"))
local AnchorIndex = require(script.Parent:WaitForChild("WorldEffectAnchorIndex"))
local socketsEnabled = require(Shared:WaitForChild("GameOptions")).WorldSocketsEnabled()
local settings = Options.rotations and Options.rotations.windmill_02
local Controller = {}
local SLUG_ATTR, SLUG = "Game1DecoAssetSlug", "windmill_02"
local STEP, OBSERVE = 1 / 30, 0.25
local entries, nearby, rotors, doors = {}, {}, {}, {}
local index = AnchorIndex.new(function(model)
    local entry = entries[model]
    return entry and (entry.rotor and entry.rotor.pivot.Position or model:GetPivot().Position)
end)
local started, connection, accumulator = false, nil, 0

local function stopIfIdle()
    if connection and not next(rotors) and not next(doors) then
        connection:Disconnect()
        connection = nil
    end
end

local function ensureRunning()
    if connection or (not next(rotors) and not next(doors)) then return end
    accumulator = 0
    connection = RunService.RenderStepped:Connect(PerformanceProbe.Wrap("World.Windmill", function(dt)
        accumulator = accumulator + dt
        if accumulator < STEP then return end
        accumulator = accumulator % STEP
        local now = Workspace:GetServerTimeNow()
        for model, rotor in pairs(rotors) do
            if entries[model] and model.Parent then Rotor.Update(rotor, now, settings.secondsPerRevolution)
            else rotors[model] = nil end
        end
        for model, door in pairs(doors) do
            if not entries[model] or not model.Parent or not Door.Update(model, door, now) then doors[model] = nil end
        end
        stopIfIdle()
    end))
end

local function refreshDoor(model, entry)
    doors[model] = nil
    if entry.door then
        if entry.near then
            if Door.Update(model, entry.door, Workspace:GetServerTimeNow()) then doors[model] = entry.door end
        else
            -- Distant state changes still settle the hinge once. Entering the
            -- range never shows a stale closed/open pose.
            Door.Settle(model, entry.door)
        end
    end
    ensureRunning()
    stopIfIdle()
end

local function setNear(model, entry, value)
    if entry.near == value then return end
    entry.near = value
    nearby[model] = value and true or nil
    rotors[model] = value and settings and settings.enabled and entry.rotor or nil
    if rotors[model] then Rotor.Update(rotors[model], Workspace:GetServerTimeNow(), settings.secondsPerRevolution) end
    refreshDoor(model, entry)
end

local function dispose(model)
    local entry = entries[model]
    if not entry then return end
    entries[model], nearby[model], rotors[model], doors[model] = nil, nil, nil, nil
    index:Remove(model)
    for _, connection in ipairs(entry.connections) do connection:Disconnect() end
    if entry.rotor then Rotor.Reset(entry.rotor) end
    if entry.door then Door.Reset(entry.door) end
    stopIfIdle()
end

local function rebind(model)
    local entry = entries[model]
    if not entry then return end
    rotors[model], doors[model] = nil, nil
    if entry.rotor then Rotor.Reset(entry.rotor) end
    if entry.door then Door.Reset(entry.door) end
    entry.rotor = Rotor.Bind(model)
    entry.door = socketsEnabled and Door.Bind(model) or nil
    if entry.rotor or entry.door then index:Track(model); index:Invalidate(model)
    else index:Remove(model) end
    local wasNear = entry.near
    entry.near = nil
    if wasNear ~= nil then setNear(model, entry, wasNear)
    else refreshDoor(model, entry) end
end

local function scheduleRebind(model)
    local entry = entries[model]
    if not entry or entry.pending then return end
    entry.pending = true
    task.defer(function()
        if entries[model] ~= entry then return end
        entry.pending = false
        rebind(model)
    end)
end

local function discover(model)
    if model:GetAttribute(SLUG_ATTR) ~= SLUG or not model:IsDescendantOf(Workspace) or entries[model] then return end
    local entry = {connections = {}, pending = false}
    entries[model] = entry
    rebind(model)
    table.insert(entry.connections, model:GetAttributeChangedSignal(SLUG_ATTR):Connect(function()
        if model:GetAttribute(SLUG_ATTR) ~= SLUG then dispose(model) end
    end))
    local function topology(child)
        if child.Name == "blades" or child.Name == "fabric" or (socketsEnabled and child.Name == "windmill_door_socket") then
            scheduleRebind(model)
        end
    end
    table.insert(entry.connections, model.DescendantAdded:Connect(topology))
    table.insert(entry.connections, model.DescendantRemoving:Connect(topology))
    table.insert(entry.connections, model.AncestryChanged:Connect(function()
        if not model:IsDescendantOf(Workspace) then dispose(model) end
    end))
    if socketsEnabled then
        for _, name in ipairs({"Game1WindmillDoorOpen", "Game1WindmillDoorChangedAt"}) do
            table.insert(entry.connections, model:GetAttributeChangedSignal(name):Connect(function()
                if entries[model] ~= entry then return end
                if entry.near and entry.door then
                    -- Read the timestamp and state together at the visual tick.
                    doors[model] = entry.door
                    ensureRunning()
                else refreshDoor(model, entry) end
            end))
        end
    end
end

local function observe()
    local camera = Workspace.CurrentCamera
    local candidates = {}
    if camera then
        candidates = index:Query(camera.CFrame.Position, Distances.SearchRadius("windmill"))
    end
    for model in pairs(nearby) do candidates[model] = true end
    for model in pairs(candidates) do
        local entry = entries[model]
        if entry then
            local anchor = entry.rotor and entry.rotor.pivot.Position or model:GetPivot().Position
            local visible = camera ~= nil and Distances.InRange("windmill", (anchor - camera.CFrame.Position).Magnitude, entry.near)
            setNear(model, entry, visible)
        end
    end
end

function Controller.Start()
    if started then return end
    started = true
    if not settings then warn("[game1][windmill] rotations config missing; rotor disabled") end
    Workspace.DescendantAdded:Connect(function(object)
        if object:IsA("Model") then task.defer(function() discover(object) end) end
    end)
    for _, object in ipairs(Workspace:GetDescendants()) do
        if object:IsA("Model") then discover(object) end
    end
    local scan = PerformanceProbe.Wrap("World.WindmillObserve", observe)
    task.spawn(function()
        while true do scan(); task.wait(OBSERVE) end
    end)
end

return table.freeze(Controller)
