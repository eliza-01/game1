--!strict
-- Server owns each house's chest state. The asset is shared/cached by the
-- existing socket mount service. Interaction and lock policy are shared with doors.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Rig = require(Shared:WaitForChild("world"):WaitForChild("HouseChestRig"))
local Options = require(Shared:WaitForChild("GameOptionsRegistry"))
local Registry = require(Shared:WaitForChild("world"):WaitForChild("LocationAssetRegistry"))
local Mount = require(script.Parent:WaitForChild("HouseSocketAssetMount"))
local Padlock = require(script.Parent:WaitForChild("HousePadlockService"))
local Keys = require(script.Parent:WaitForChild("HouseKeys"))
local Visuals = require(script.Parent:WaitForChild("HousePadlockVisuals"))
local Policy = require(script.Parent:WaitForChild("HouseDoorActions"))
local Settings = Options.assetMechanics.chest_01
local Service = {}
local SLUG = "chest_01"
local OPEN = "Game1ChestOpen"
local LOCK = "Game1ChestPadlockAttached"
local STATUS = "Game1ChestStatus"
local MOUNTS = table.freeze({Rig.LockName})
type Entry = {socket: Attachment, model: Model?, lock: Attachment?, moving: boolean, changed: () -> (), connection: RBXScriptConnection?}
local entries: {[Model]: Entry} = {}
local warned: {[string]: boolean} = {}

local function ready(house: Model): Entry?
    local entry = entries[house]
    if entry and entry.model and entry.model.Parent == house and entry.lock and entry.lock:IsDescendantOf(entry.model) then
        return entry
    end
    return nil
end

local function updateLock(house: Model, entry: Entry)
    if entry.model and entry.lock then
        Visuals.SetAttached(entry.model, {[Rig.LockName] = entry.lock}, Padlock.IsAttached(house, true, LOCK), MOUNTS)
    end
end

local function unavailable(entry: Entry, reason: string)
    entry.socket:SetAttribute(STATUS, reason)
    if not warned[reason] then
        warned[reason] = true
        warn("[game1][chest] " .. reason)
    end
    entry.changed()
end

function Service.Register(house: Model, socket: Attachment, changed: () -> ())
    if entries[house] then return end
    local entry: Entry = {socket = socket, model = nil, lock = nil, moving = false, changed = changed, connection = nil}
    entries[house] = entry
    local definition = Registry.assets[SLUG]
    if not definition or definition.status ~= "PUBLISHED" then
        unavailable(entry, "chest_01 is not registered and published in Location Assets")
        return
    end
    socket:SetAttribute(STATUS, "loading")
    -- Loading cloud assets may yield; it must never delay other house sockets.
    task.defer(function()
        if entries[house] ~= entry then return end
        local ok, model = pcall(Mount.Spawn, SLUG, nil, socket)
        if entries[house] ~= entry or not socket:IsDescendantOf(house) or not house:IsDescendantOf(Workspace) then
            if ok and model then model:Destroy() end
            return
        end
        if not ok or not model then
            unavailable(entry, "chest_01 asset mount unavailable")
            return
        end
        local bound, binding, reason = pcall(Rig.Bind, model)
        if not bound or not binding then
            model:Destroy()
            unavailable(entry, "invalid chest_01 rig: " .. tostring(if bound then reason else binding))
            return
        end
        local open = house:GetAttribute(OPEN) == true
        Padlock.Ensure(house, true, open, LOCK)
        if Padlock.IsAttached(house, true, LOCK) then open = false end
        house:SetAttribute(OPEN, open)
        entry.model, entry.lock = model, binding.lock
        model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
        model:SetAttribute(Rig.Transition, if open then Workspace:GetServerTimeNow() - Settings.openSeconds - 1 else 0)
        CollectionService:AddTag(model, Rig.Tag)
        model.Parent = house
        entry.connection = model.AncestryChanged:Connect(function()
            if entries[house] ~= entry or model.Parent == house then return end
            if entry.connection then entry.connection:Disconnect(); entry.connection = nil end
            entry.model, entry.lock, entry.moving = nil, nil, false
            Visuals.Clear(model)
            if socket.Parent then unavailable(entry, "chest_01 removed from house") end
        end)
        socket:SetAttribute(STATUS, "ready")
        updateLock(house, entry)
        entry.changed()
    end)
end

function Service.Actions(house: Model)
    local entry = ready(house)
    if not entry then return nil, nil end
    return Policy.ResolveChest(house:GetAttribute(OPEN) == true, entry.moving, true,
        Padlock.IsAttached(house, true, LOCK))
end

function Service.Interact(house: Model, player: Player, action: any): (boolean, string)
    local entry = ready(house)
    if not entry or not entry.model or not action then return false, "" end
    local primary, alternate = Service.Actions(house)
    if action ~= primary and action ~= alternate then return false, "" end
    if not Keys.Has(player, house, "chest") then return false, "Нужен ключ от сундука" end
    local open = house:GetAttribute(OPEN) == true
    if action.kind == "lock" then
        local ok, reason = Padlock.Toggle(house, player, "chest", true, open, entry.moving, LOCK)
        if ok then updateLock(house, entry) end
        return ok, reason
    end
    if action.kind ~= "chest" or entry.moving or Padlock.IsAttached(house, true, LOCK) then return false, "" end
    local targetOpen = not open
    entry.moving = true
    house:SetAttribute(OPEN, targetOpen)
    local now = Workspace:GetServerTimeNow()
    entry.model:SetAttribute(Rig.Transition, if targetOpen then now else -now)
    local duration = if targetOpen then Settings.openSeconds else Settings.closeSeconds
    task.delay(duration, function()
        if entries[house] ~= entry then return end
        entry.moving = false
        entry.changed()
    end)
    return true, ""
end

function Service.Unregister(house: Model)
    local entry = entries[house]
    if not entry then return end
    entries[house] = nil
    if entry.connection then entry.connection:Disconnect() end
    if entry.model then
        Visuals.Clear(entry.model)
        entry.model:Destroy()
    end
    -- Preserve the house's independent open/lock attributes across an explicit
    -- rebind. Removal of the house itself naturally destroys session state.
    if entry.socket.Parent then entry.socket:SetAttribute(STATUS, nil) end
end

return table.freeze(Service)
