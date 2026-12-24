-- Fireplace and environment asset loops follow current replicated state, never action history.
-- One nearest source per loop kind; shared bounded pool, no timer or frame loop.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Grid = require(Shared:WaitForChild("world"):WaitForChild("SpatialEnvelopeGrid"))
local Cues = require(Shared:WaitForChild("audio"):WaitForChild("WorldInteractionCues"))
local Engine = require(script.Parent:WaitForChild("SoundEngine"))
local Loops = {}
local started = false
local MOVE_STEP = 1
local SWITCH_MARGIN = 2
local RETRY_SECONDS = 1

function Loops.Start()
    if started or not Cues.HasLoops() then return end
    started = true
    local player = Players.LocalPlayer
    local avatar = player.Character
    local grid = Grid.new(64)
    local rows, slots, warm = {}, {}, {}
    local radius, serial = 0, 0
    local queued = false
    local cameraConnection, lastListener
    for _, name in ipairs({Cues.FireLoop, Cues.CookLoop, Cues.TorchLoop}) do
        local row = Cues.Loop(name)
        if row then
            local slot = {
                name = name, key = "world:" .. name, cue = row.cue, radius = row.radius,
                source = nil, nextTry = 0,
            }
            slots[#slots + 1] = slot
            warm[#warm + 1] = row.cue
            radius = math.max(radius, row.radius)
        end
    end
    Engine.WarmCues(warm, Engine.Priority.Ambient)

    local function refresh()
        queued = false
        local camera = Workspace.CurrentCamera
        local listener = camera and avatar and camera.CFrame.Position
        lastListener = listener
        local nearby = listener and grid:QueryRadius(listener.X, listener.Z, radius)
        local now = os.clock()
        for _, slot in ipairs(slots) do
            local best, distance, currentDistance = nil, slot.radius, nil
            if nearby then
                for record in pairs(nearby) do
                    local eligible = if slot.name == Cues.TorchLoop then record.torchActive
                        elseif slot.name == Cues.FireLoop then record.burning else record.cooking
                    if not eligible then continue end
                    local d = (record.socket.WorldPosition - listener).Magnitude
                    if d >= slot.radius then continue end
                    if record == slot.source then currentDistance = d end
                    if d < distance or (d == distance and best and record.order < best.order) then
                        best, distance = record, d
                    end
                end
            end
            if currentDistance and currentDistance <= distance + SWITCH_MARGIN then best = slot.source end
            if best ~= slot.source then
                if slot.source then Engine.StopLoop(slot.key) end
                slot.source, slot.nextTry = best, 0
            end
            if best and now >= slot.nextTry and not Engine.LoopState(slot.key) then
                slot.nextTry = now + RETRY_SECONDS
                Engine.StartLoop(slot.key, best.socket, slot.cue, "Objects", Engine.Priority.Ambient)
            end
        end
    end
    local function schedule()
        if queued then return end
        queued = true
        task.defer(refresh)
    end
    local function remove(socket)
        local record = rows[socket]
        if not record then return end
        rows[socket] = nil
        grid:Remove(record)
        for _, connection in ipairs(record.connections) do connection:Disconnect() end
        if record.carrierConnection then record.carrierConnection:Disconnect() end
        schedule()
    end
    local function add(socket, isTorch)
        if rows[socket] or not socket:IsA("Attachment") then return end
        serial += 1
        local record = {socket = socket, order = serial, connections = {}, isTorch = isTorch == true}
        rows[socket] = record
        local function changed()
            if record.isTorch then
                record.torchActive = true -- server registers only burning authored torch bones
            else
                local fuel = socket:GetAttribute("Game1FireplaceFuelState")
                record.burning = fuel == "fire" or fuel == "firewood"
                record.cooking = type(fuel) == "string" and socket:GetAttribute("Game1FireplaceCookState") == "cooking"
            end
            if socket:IsDescendantOf(Workspace) and (record.burning or record.cooking or record.torchActive) then
                local point = socket.WorldPosition
                grid:Set(record, point.X, point.Z, 0)
            else
                record.burning, record.cooking, record.torchActive = false, false, false
                grid:Remove(record)
            end
            schedule()
        end
        local function rebound()
            if record.carrierConnection then record.carrierConnection:Disconnect() end
            local carrier = socket:FindFirstAncestorWhichIsA("BasePart")
            record.carrierConnection = carrier and carrier:GetPropertyChangedSignal("CFrame"):Connect(changed)
            changed()
        end
        if not record.isTorch then
            for _, attr in ipairs({"Game1FireplaceFuelState", "Game1FireplaceCookState"}) do
                table.insert(record.connections, socket:GetAttributeChangedSignal(attr):Connect(changed))
            end
        end
        table.insert(record.connections, socket:GetPropertyChangedSignal("CFrame"):Connect(changed))
        table.insert(record.connections, socket.AncestryChanged:Connect(rebound))
        rebound()
    end
    local function bindCamera()
        if cameraConnection then cameraConnection:Disconnect(); cameraConnection = nil end
        local camera = Workspace.CurrentCamera
        if camera then
            cameraConnection = camera:GetPropertyChangedSignal("CFrame"):Connect(function()
                if avatar and grid.count > 0
                    and (not lastListener or (camera.CFrame.Position - lastListener).Magnitude >= MOVE_STEP) then
                    schedule()
                end
            end)
        end
        schedule()
    end

    if Cues.Loop(Cues.FireLoop) or Cues.Loop(Cues.CookLoop) then
        CollectionService:GetInstanceAddedSignal(Cues.FireSourceTag):Connect(function(socket) add(socket, false) end)
        CollectionService:GetInstanceRemovedSignal(Cues.FireSourceTag):Connect(remove)
        for _, socket in ipairs(CollectionService:GetTagged(Cues.FireSourceTag)) do add(socket, false) end
    end
    if Cues.Loop(Cues.TorchLoop) then
        CollectionService:GetInstanceAddedSignal(Cues.TorchSourceTag):Connect(function(socket) add(socket, true) end)
        CollectionService:GetInstanceRemovedSignal(Cues.TorchSourceTag):Connect(remove)
        for _, socket in ipairs(CollectionService:GetTagged(Cues.TorchSourceTag)) do add(socket, true) end
    end
    Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
    player.CharacterRemoving:Connect(function(character)
        if avatar == character then avatar = nil; schedule() end
    end)
    player.CharacterAdded:Connect(function(character)
        avatar = character
        schedule()
    end)
    bindCamera()
end

return table.freeze(Loops)
