-- Ambient source registration for authored ground/wall torches only.
-- Existing environment placement observers, no workspace scan or recurring work.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Cues = require(Shared:WaitForChild("audio"):WaitForChild("WorldInteractionCues"))
local Environment = require(script.Parent:WaitForChild("EnvironmentAssetService"))
local Service = {}
local records = {}
local started = false
local TAG = Cues.TorchSourceTag

local function isTorch(slug)
    return type(slug) == "string" and (slug:match("^ground_torch_%d+$") ~= nil or slug:match("^wall_torch_%d+$") ~= nil)
end
local function flameBone(obj, model)
    if not (obj:IsA("Fire") or (obj:IsA("ParticleEmitter") and obj:GetAttribute("Game1BlockFire") == true)) then return nil end
    local node = obj.Parent
    while node and node ~= model do
        if node:IsA("Bone") then return if node.Name == "fire_bone" then node else nil end
        if not node:IsA("Attachment") then return nil end
        node = node.Parent
    end
    return nil
end
local function disconnectAll(list)
    for _, connection in ipairs(list) do connection:Disconnect() end
    table.clear(list)
end
local function remove(model)
    local record = records[model]
    if not record then return end
    records[model] = nil
    disconnectAll(record.connections)
    disconnectAll(record.flameConnections)
    for bone in pairs(record.tagged) do CollectionService:RemoveTag(bone, TAG) end
end
local function observe(model, definition)
    remove(model)
    if not definition or not isTorch(definition.slug) then return end
    local record = {connections = {}, flameConnections = {}, tagged = {}, queued = false}
    records[model] = record
    local function refresh()
        record.queued = false
        if records[model] ~= record then return end
        disconnectAll(record.flameConnections)
        local active = {}
        local function schedule()
            if record.queued then return end
            record.queued = true
            task.defer(refresh)
        end
        for _, obj in ipairs(model:GetDescendants()) do
            local bone = flameBone(obj, model)
            if not bone then continue end
            local desired = obj:GetAttribute("Game1GameplayFireEnabled")
            if type(desired) ~= "boolean" then desired = obj.Enabled end
            if desired then active[bone] = true end
            table.insert(record.flameConnections, obj:GetPropertyChangedSignal("Enabled"):Connect(schedule))
            table.insert(record.flameConnections, obj:GetAttributeChangedSignal("Game1GameplayFireEnabled"):Connect(schedule))
        end
        for bone in pairs(record.tagged) do
            if not active[bone] then CollectionService:RemoveTag(bone, TAG) end
        end
        for bone in pairs(active) do
            if not record.tagged[bone] then CollectionService:AddTag(bone, TAG) end
        end
        record.tagged = active
    end
    local function schedule(obj)
        if record.queued then return end
        if not (obj:IsA("Bone") or obj:IsA("Attachment") or obj:IsA("Fire") or obj:IsA("ParticleEmitter")) then return end
        record.queued = true
        task.defer(refresh)
    end
    table.insert(record.connections, model.DescendantAdded:Connect(schedule))
    table.insert(record.connections, model.DescendantRemoving:Connect(schedule))
    refresh()
end
function Service.Start()
    if started or not Cues.Loop(Cues.TorchLoop) then return end
    started = true
    Environment.Observe(observe)
end
return table.freeze(Service)
