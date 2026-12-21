--!strict
-- Runtime registry of managed, placed homes and their *actual* imported
-- spatial sockets. No fabricated socket positions, no per-frame Workspace scans.
local PlayerSpatialIndex = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("PlayerSpatialIndex"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PublishedDebugAccess = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local WorldWarp = require(Shared:WaitForChild("character"):WaitForChild("CharacterWorldWarp"))
local Volumes = require(Shared:WaitForChild("world"):WaitForChild("SocketVolumeBindings"))
local Contract = require(Shared:WaitForChild("world"):WaitForChild("HouseSocketContract"))
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local SpawnOrientation = require(Shared:WaitForChild("world"):WaitForChild("HouseSpawnOrientation"))
local Door = require(script.Parent:WaitForChild("HouseDoorService"))
local Hinges = require(script.Parent:WaitForChild("HouseHingeService"))
local DoorActions = require(script.Parent:WaitForChild("HouseDoorActions"))
local Padlock = require(script.Parent:WaitForChild("HousePadlockService"))
local Keys = require(script.Parent:WaitForChild("HouseKeys"))
local PadlockVisuals = require(script.Parent:WaitForChild("HousePadlockVisuals"))
local Elevator = require(script.Parent:WaitForChild("HouseElevatorService"))
local CameraSync = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterCameraSync"))
local Effects = require(script.Parent:WaitForChild("HouseSocketEffects"))
local Discovery = require(script.Parent:WaitForChild("HouseSocketDiscovery"))
local Fireplace = require(script.Parent:WaitForChild("HouseFireplaceService"))
local Chest = require(script.Parent:WaitForChild("HouseChestService"))
local WorldAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("WorldInteractionEvents"))

local Service = {}
type Entry = {sockets: {[string]: Attachment}, connections: {RBXScriptConnection}, generated: {Instance}}
local registered: {[Model]: Entry} = {}
local started = false
type InteractionCooldown = {at: number, unlockedHouse: Model?, unlockedSocket: string?}
local cooldown: {[Player]: InteractionCooldown} = {}
local INTERACTION_COOLDOWN = 0.45
local feedback: RemoteEvent? = nil
type RefreshRequest = {force: boolean}
local refreshQueued: {[Model]: RefreshRequest} = {}
local watchedRoots: {[Model]: {RBXScriptConnection}} = {}
-- A Studio debug request may arrive after a house was inserted by an authoring
-- plugin. Only that explicit request is allowed to rescan the whole Workspace.
local reconcileWorld: (() -> {[string]: number})? = nil

local function rootPosition(player: Player): Vector3?
    local root = SpatialRoot.Get(player)
    return if root then root.Position else nil
end

local function getFrame(socket: Attachment): CFrame
    if socket:IsA("Bone") then return socket.TransformedWorldCFrame end
    return socket.WorldCFrame
end

-- Door is the only authored interaction. The physical mounts merely enable
-- the lock state/visual; they never acquire their own USE/AIM or remote action.
local function hasDoorLock(house: Model, entry: Entry): boolean
    local authored = Volumes.Definition(house)
    return authored ~= nil and authored.sockets["door_01_hinge_socket"] ~= nil
        and entry.sockets["door_01_hinge_socket"] ~= nil
        and Contract.HasPadlock(entry.sockets)
end

local function doorActions(entry: Entry, house: Model)
    local door = house:FindFirstChild("DoorAssembly")
    local authored = Volumes.Definition(house)
    if not door or not door:IsA("Model") or not Door.Ready(house)
        or not authored or not authored.sockets["door_01_hinge_socket"] then return nil, nil end
    local hasLock = hasDoorLock(house, entry)
    return DoorActions.Resolve(door:GetAttribute("Game1DoorOpen") == true, Door.IsMoving(house),
        hasLock, Padlock.IsAttached(house, hasLock))
end

local function applyDoorAction(prompt: Instance?, action: any)
    if not prompt or not prompt:IsA("ProximityPrompt") then return end
    if action then
        prompt.ActionText = action.text
        prompt:SetAttribute("Game1InteractionIcon", action.icon)
    end
    prompt.Enabled = action ~= nil
end

-- The same state policy drives both descriptors on the ONE registered door.
local function updateDoorPrompts(entry: Entry, house: Model)
    local primary, alternate = doorActions(entry, house)
    local socket = entry.sockets["door_01_hinge_socket"]
    if socket then
        applyDoorAction(socket:FindFirstChild("Game1HouseInteraction"), primary)
        applyDoorAction(socket:FindFirstChild("Game1HouseInteractionAlternate"), alternate)
    end
    local hasLock = hasDoorLock(house, entry)
    if hasLock then
        local locked = Padlock.IsAttached(house, hasLock)
        PadlockVisuals.SetAttached(house, entry.sockets, locked)
    else
        PadlockVisuals.Clear(house)
    end
end

local function updateChestPrompts(entry: Entry, house: Model)
    local socket = entry.sockets["chest_01_socket"]
    if not socket then return end
    local primary, alternate = Chest.Actions(house)
    applyDoorAction(socket:FindFirstChild("Game1HouseInteraction"), primary)
    applyDoorAction(socket:FindFirstChild("Game1HouseInteractionAlternate"), alternate)
end

local function updateShutterPrompt(entry: Entry, house: Model, name: string)
    local socket = entry.sockets[name]
    if not socket then return end
    local action = nil
    if Hinges.Ready(house,name) and not Hinges.IsMoving(house,name) then
        local open = Hinges.IsOpen(house,name)
        -- Use the approved shutter pictogram in both directions. ActionText
        -- still says which operation the server is currently offering.
        action = {text=if open then "Закрыть ставню" else "Открыть ставню",icon="ShutterOpen"}
    end
    applyDoorAction(socket:FindFirstChild("Game1HouseInteraction"),action)
end

local function handleInteraction(house: Model, name: string, player: Player, key: string, origin: any, direction: any)
    local entry = registered[house]
    local socket = entry and entry.sockets[name]
    local definition = Contract.Get(name)
    if not entry or not socket or not socket:IsDescendantOf(house) or not definition or not definition.interact then return end
    if key ~= "E" and key ~= "F" then return end
    if definition.role ~= "elevator" and definition.role ~= "door" and definition.role ~= "fireplace" and definition.role ~= "chest" and key ~= "E" then return end
    -- Resolve the current server-owned action, not the client label or a
    -- separate lock socket. Reuse the exact policy that produces the HUD.
    local doorAction: any = nil
    if definition.role == "elevator" then
        local offered = false
        for _, option in Elevator.Options(entry.sockets, name) do
            if option.key == key then offered = true; break end
        end
        if not offered then return end
    elseif definition.role == "door" then
        local primary, alternate = doorActions(entry, house)
        doorAction = if key == "E" then primary else alternate
        if not doorAction then return end
    elseif definition.role == "chest" then
        local primary, alternate = Chest.Actions(house)
        doorAction = if key == "E" then primary else alternate
        if not doorAction then return end
    end
    local pos = rootPosition(player)
    local prompt = socket:FindFirstChild(if key=="E" then "Game1HouseInteraction" else "Game1HouseInteractionAlternate")
    if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return end
    if not pos or not Volumes.Allows(house,name,pos,origin,direction) then return end
    local now = os.clock()
    local previous = cooldown[player]
    -- E unlock -> E open is one legitimate two-action sequence. Only a
    -- successful unlock by this player on this exact house AND socket grants the bypass.
    -- Every other request keeps the existing throttle; validation above and
    -- the moving-door policy still apply to both actions.
    local followsUnlock = previous and previous.unlockedHouse == house
        and previous.unlockedSocket == name
        and doorAction and (doorAction.icon == "DoorOpen" or doorAction.opening == true)
    -- Each shutter already rejects reentry while its own hinge is moving.
    -- Do not throttle unrelated leaves with the global E/F action cooldown:
    -- the second shutter must open while the first is still animating.
    if definition.role ~= "shutter" and previous and now - previous.at < INTERACTION_COOLDOWN and not followsUnlock then return end
    local current: InteractionCooldown = {at = now, unlockedHouse = nil, unlockedSocket = nil}
    if definition.role ~= "shutter" then cooldown[player] = current end
    if definition.role == "door" then
        if not Keys.Has(player, house, "door") then
            if feedback then feedback:FireClient(player, "Нужен ключ от дома") end
            return
        end
        if doorAction.kind == "lock" then
            local door = house:FindFirstChild("DoorAssembly")
            local open = door ~= nil and door:GetAttribute("Game1DoorOpen") == true
            local ok, reason = Padlock.Toggle(house, player, "door", hasDoorLock(house, entry), open, Door.IsMoving(house))
            if ok then WorldAudio.Emit(if doorAction.locking then "lock" else "unlock", socket) end
            if ok and doorAction.icon == "LockOpen" then
                current.unlockedHouse = house
                current.unlockedSocket = name
            end
            if not ok and feedback then feedback:FireClient(player, reason) end
        elseif doorAction.kind == "door" then
            local ok, reason = Door.Toggle(house, player)
            if ok then
                WorldAudio.Emit(if Hinges.IsOpen(house,name) then "door_open" else "door_close", socket)
            else
                warn("[game1][house-socket] " .. reason)
                if feedback then
                    feedback:FireClient(player, if RunService:IsStudio() then "Дверь недоступна: " .. reason else "Дверь недоступна")
                end
            end
        end
        updateDoorPrompts(entry, house)
    elseif definition.role == "elevator" then
        local _ok, message = Elevator.Move(player, entry.sockets, name, key)
        if feedback then feedback:FireClient(player, message) end
    elseif definition.role == "chest" then
        local ok, reason = Chest.Interact(house, player, doorAction)
        if ok then
            local cue = if doorAction.kind == "lock" then (if doorAction.locking then "lock" else "unlock")
                else (if doorAction.opening then "chest_open" else "chest_close")
            WorldAudio.Emit(cue, socket)
        end
        if ok and doorAction.icon == "LockOpen" then
            current.unlockedHouse = house
            current.unlockedSocket = name
        end
        if not ok and reason ~= "" and feedback then feedback:FireClient(player, reason) end
        updateChestPrompts(entry, house)
    elseif definition.role == "fireplace" then
        Fireplace.Interact(house, player, key)
    elseif definition.role == "shutter" then
        local ok, reason = Hinges.Toggle(house,name,function()
            if registered[house] == entry then updateShutterPrompt(entry,house,name) end
        end)
        if ok then WorldAudio.Emit(if Hinges.IsOpen(house,name) then "shutter_open" else "shutter_close", socket)
        elseif feedback then feedback:FireClient(player,reason) end
    end
end

local function clear(house: Model)
    local entry = registered[house]
    if not entry then return end
    registered[house] = nil
    for _, record in cooldown do
        if record.unlockedHouse == house then record.unlockedHouse = nil end
    end
    refreshQueued[house] = nil
    -- Disconnect house-owned listeners before destroying generated children.
    for _, connection in entry.connections do connection:Disconnect() end
    Chest.Unregister(house)
    Door.Cleanup(house)
    Fireplace.Unregister(house)
    PadlockVisuals.Clear(house)
    for _, generated in entry.generated do generated:Destroy() end
end

local function register(house: Model)
    if registered[house] or not Discovery.IsHouse(house) then return end
    local entry: Entry = {sockets = {}, connections = {}, generated = {}}
    local chimneySmoke: ParticleEmitter? = nil
    registered[house] = entry
    local missing = {}
    local foundCount = 0
    -- Share the same duplicate/hinge resolution with client and authoring.
    local socketByName = Volumes.Anchors(house)
    local authored = Volumes.Definition(house)
    local definitions = Contract.ForAnchors(socketByName, authored)
    -- Resolve every socket before creating interaction prompts: an elevator
    -- must see its destination floors even if the source sorts first.
    for _, definition in definitions do
        local found = socketByName[definition.name]
        local duplicate = found == false
        if duplicate or not found then
            if duplicate or not definition.optional or (authored and authored.sockets[definition.name]) then
                table.insert(missing, definition.name .. (if duplicate then " (duplicate)" else " (missing)"))
            end
            continue
        end
        entry.sockets[definition.name] = found :: Attachment
        foundCount += 1
    end
    Hinges.Register(house,entry.sockets)
    local doorAssembly = house:FindFirstChild("DoorAssembly")
    Padlock.Ensure(house, hasDoorLock(house, entry), doorAssembly ~= nil and doorAssembly:GetAttribute("Game1DoorOpen") == true)

    local function createPrompt(socket: Attachment, definition: Contract.SocketDefinition, key: string, action: string)
        local prompt = Instance.new("ProximityPrompt")
        prompt.Name = if key == "F" then "Game1HouseInteractionAlternate" else "Game1HouseInteraction"
        prompt:SetAttribute("Game1HouseSocketName", definition.name)
        prompt.ActionText = action
        prompt.ObjectText = ""
        prompt.KeyboardKeyCode = if key == "F" then Enum.KeyCode.F else Enum.KeyCode.E
        prompt.HoldDuration = 0
        prompt.MaxActivationDistance = 0
        prompt.RequiresLineOfSight = false
        prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
        prompt.Style = Enum.ProximityPromptStyle.Custom
        prompt.Parent = socket
        table.insert(entry.generated, prompt)
    end

    for _, definition in definitions do
        local socket = entry.sockets[definition.name]
        if not socket then continue end
        if definition.interact and authored and authored.sockets[definition.name] then
            if definition.role == "elevator" then
                for _, option in Elevator.Options(entry.sockets, definition.name) do
                    createPrompt(socket, definition, option.key, option.action)
                end
            else
                createPrompt(socket, definition, "E", definition.action)
                if definition.role == "door" and hasDoorLock(house, entry) then
                    createPrompt(socket, definition, "F", "Навесить замок · ключ")
                elseif definition.role == "chest" then
                    createPrompt(socket, definition, "F", "Навесить замок · ключ")
                elseif definition.role == "fireplace" then
                    createPrompt(socket, definition, "F", "Убрать котел")
                end
            end
        end
        if definition.role == "shutter" then
            updateShutterPrompt(entry,house,definition.name)
        elseif definition.role == "chest" then
            updateChestPrompts(entry, house) -- disabled until a real validated asset is ready
            Chest.Register(house, socket, function()
                if registered[house] == entry then updateChestPrompts(entry, house) end
            end)
        elseif definition.role == "chimney" then
            chimneySmoke = Effects.StartSmoke(socket)
            chimneySmoke.Enabled = false
            table.insert(entry.generated, chimneySmoke)
        elseif definition.role == "fireplace" then
            Fireplace.Register(house, socket, entry.generated)
        end
    end
    if chimneySmoke then Fireplace.BindChimney(house, chimneySmoke) end
    do
        local socket = entry.sockets["fireplace_01_socket"]
        local definition = Contract.Get("fireplace_01_socket")
        if socket and definition and definition.interact then
            Fireplace.BindPrompts(house, socket,
                socket:FindFirstChild("Game1HouseInteraction") :: ProximityPrompt?,
                socket:FindFirstChild("Game1HouseInteractionAlternate") :: ProximityPrompt?)
        end
    end
    local door = house:FindFirstChild("DoorAssembly")
    if door and door:IsA("Model") then
        for _, attribute in {"Game1DoorOpen", "Game1DoorMoving"} do
            table.insert(entry.connections, door:GetAttributeChangedSignal(attribute):Connect(function()
                updateDoorPrompts(entry, house)
            end))
        end
    end
    table.insert(entry.connections, house:GetAttributeChangedSignal("Game1PadlockAttached"):Connect(function()
        updateDoorPrompts(entry, house)
    end))
    updateDoorPrompts(entry, house)
    if #missing > 0 then
        -- Honest diagnosis: unweighted root Bones may not survive Roblox import.
        house:SetAttribute("Game1RuntimeMissingSockets", table.concat(missing, ", "))
        if foundCount > 0 then
            warn("[game1][house-socket] " .. house.Name .. ": " .. table.concat(missing, ", "))
        end
    else
        house:SetAttribute("Game1RuntimeMissingSockets", "")
    end
end

-- Studio refresh is explicit (HS REFRESH / TP), never a Heartbeat scan.
function Service.Reconcile(): {[string]: number}
    if not RunService:IsStudio() or not reconcileWorld then
        return {candidates = 0, repaired = 0, houses = 0, sockets = 0, prompts = 0}
    end
    return reconcileWorld()
end

function Service.FindNearest(player: Player, socketName: string): (Model?, Attachment?)
    if not Contract.Get(socketName) then return nil, nil end
    local pos = rootPosition(player)
    if not pos then return nil, nil end
    local nearest: Model? = nil
    local attachment: Attachment? = nil
    local distance = math.huge
    for house, entry in registered do
        local socket = entry.sockets[socketName]
        if socket and house.Parent then
            local d = (getFrame(socket).Position - pos).Magnitude
            if d < distance then
                distance = d
                nearest, attachment = house, socket
            end
        end
    end
    return nearest, attachment
end

function Service.GetDebugStatus(player: Player): {any}
    local rows = {}
    local anchors = {}
    for _, entry in registered do
        for name in entry.sockets do anchors[name] = true end
    end
    for _, definition in Contract.ForAnchors(anchors,nil) do
        local house, socket = Service.FindNearest(player, definition.name)
        table.insert(rows, {name = definition.name, role = definition.role,
            registered = house ~= nil and Volumes.Resolve(house,definition.name) ~= nil, found = socket ~= nil,
            house = if house then house.Name else "", action = definition.action})
    end
    return rows
end

function Service.GetDebugKey(player: Player): boolean
    return Keys.Has(player)
end

function Service.SetDebugKey(player: Player, owned: any): any
    if not PublishedDebugAccess.ServerAllowed(player) or typeof(owned) ~= "boolean" then
        return {ok = false, error = "Studio only; key state must be boolean"}
    end
    if not Keys.SetTestEnabled(player, owned) then return {ok = false, error = "Studio only"} end
    return {ok = true, owned = Keys.Has(player)}
end

function Service.TeleportDebug(player: Player, name: any): any
    if not PublishedDebugAccess.ServerAllowed(player) or typeof(name) ~= "string" then
        return {ok = false, error = "Studio only"}
    end
    local definition = Contract.Get(name)
    if not definition or definition.role ~= "spawn" then
        return {ok = false, error = "Select a spawn socket"}
    end
    local diagnostic = Service.Reconcile()
    local house, socket = Service.FindNearest(player, name)
    if not house or not socket then
        return {ok = false, error = ("Spawn socket not found (houses %d; sockets %d; candidates %d)")
            :format(diagnostic.houses, diagnostic.sockets, diagnostic.candidates)}
    end
    local character = player.Character
    local root = SpatialRoot.Get(player)
    if not character or not root then return {ok = false, error = "Character not ready"} end
    -- Bone -Y is Blender Tail -> Head (spawn forward), not character up.
    -- Project the authored heading onto world XZ and keep the rig upright.
    local targetFrame = SpawnOrientation.Upright(getFrame(socket), socket:IsA("Bone"), 3)
    if not targetFrame then
        return {ok = false, error = "Spawn socket has no horizontal forward direction: " .. name}
    end
    character:PivotTo(targetFrame)
    WorldWarp.Mark(character)
    PlayerSpatialIndex.Invalidate()
    local controller = character:FindFirstChildOfClass("ControllerManager")
    if controller then
        controller.MovingDirection = Vector3.zero
        controller.FacingDirection = targetFrame.LookVector
    end
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    CameraSync.Align(player, character, targetFrame)
    return {ok = true, house = house.Name, socket = name}
end

function Service.Start()
    if started then return end
    started = true
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "Game1Remotes"
        folder.Parent = ReplicatedStorage
    end
    WorldAudio.Start(folder)
    Fireplace.StartCookingRemote(folder)
    local remote = folder:FindFirstChild("HouseSocketFeedback")
    if not remote then
        remote = Instance.new("RemoteEvent")
        remote.Name = "HouseSocketFeedback"
        remote.Parent = folder
    end
    if remote:IsA("RemoteEvent") then feedback = remote; Fireplace.SetFeedbackRemote(remote) end
    -- Prompts are replicated presentation metadata only. Both character types
    -- use the same remote; server checks exact registered volumes and action state.
    local interactionRemote = folder:FindFirstChild("HouseSocketInteract")
    if not interactionRemote then
        interactionRemote = Instance.new("RemoteEvent")
        interactionRemote.Name = "HouseSocketInteract"
        interactionRemote.Parent = folder
    end
    if interactionRemote:IsA("RemoteEvent") then
        interactionRemote.OnServerEvent:Connect(function(player, socket: any, key: any, origin: any, direction: any)
            if typeof(socket) ~= "Instance" or not socket:IsA("Attachment")
                or (key ~= "E" and key ~= "F") then return end
            local house = Discovery.OwnerOf(socket)
            if not house then return end
            local entry = registered[house]
            if not entry or entry.sockets[socket.Name] ~= socket then return end
            handleInteraction(house, socket.Name, player, key, origin, direction)
        end)
    end
    local function safeRegister(house: Model)
        local ok, err = pcall(register, house)
        if not ok then
            -- A broken imported model must not prevent other houses from working.
            clear(house)
            warn("[game1][house-socket] registration failed " .. house:GetFullName() .. ": " .. tostring(err))
        end
    end

    local function needsRepair(house: Model, entry: Entry): boolean
        -- Real bones may become children of a previously registered shell.
        -- Compare the actual authoring sockets with the cached runtime map.
        local anchors = Volumes.Anchors(house)
        local authored = Volumes.Definition(house)
        for _, definition in Contract.ForAnchors(anchors,authored) do
            local name = definition.name
            local socket = anchors[name] or nil
            if entry.sockets[name] ~= socket then return true end
            if socket and definition.interact and authored and authored.sockets[name] then
                local options = if definition.role == "elevator" then Elevator.Options(entry.sockets, name) else {}
                local hasE = definition.role ~= "elevator"
                local hasF = (definition.role == "door" and hasDoorLock(house, entry)) or definition.role == "fireplace" or definition.role == "chest"
                for _, option in options do
                    if option.key == "E" then hasE = true end
                    if option.key == "F" then hasF = true end
                end
                if hasE and not socket:FindFirstChild("Game1HouseInteraction") then return true end
                if hasF and not socket:FindFirstChild("Game1HouseInteractionAlternate") then return true end
            end
        end
        return false
    end

    -- A topology notification is not a request to destroy runtime state. Only
    -- real authoring changes require a rebind; identity changes force one.
    local function scheduleRefresh(house: Model, force: boolean?)
        local pending = refreshQueued[house]
        if pending then
            if force then pending.force = true end
            return
        end
        local request: RefreshRequest = {force = force == true}
        refreshQueued[house] = request
        task.defer(function()
            if refreshQueued[house] ~= request then return end
            refreshQueued[house] = nil
            if not house:IsDescendantOf(Workspace) then return end
            local entry = registered[house]
            if entry and not request.force and Discovery.IsHouse(house) and not needsRepair(house, entry) then return end
            if entry then clear(house) end
            safeRegister(house)
        end)
    end

    local function watchRoot(house: Model)
        if watchedRoots[house] then return end
        local connections: {RBXScriptConnection} = {}
        watchedRoots[house] = connections
        -- Asset sync may assign the slug after parenting all of the geometry.
        table.insert(connections, house:GetAttributeChangedSignal("Game1RealEstateSlug"):Connect(function()
            scheduleRefresh(house, true)
        end))
        table.insert(connections, house:GetAttributeChangedSignal("Game1RealEstateTemplate"):Connect(function()
            scheduleRefresh(house, true)
        end))
        table.insert(connections, house.AncestryChanged:Connect(function()
            if not house:IsDescendantOf(Workspace) then
                for _, connection in connections do connection:Disconnect() end
                watchedRoots[house] = nil
                refreshQueued[house] = nil
                -- Never destroy descendants inside a hierarchy notification.
                task.defer(function()
                    if not house:IsDescendantOf(Workspace) then clear(house) end
                end)
            end
        end))
    end

    local function seeModel(model: Model)
        if not Discovery.IsPotentialHouseRoot(model) then return end
        watchRoot(model)
        if not registered[model] then scheduleRefresh(model) end
    end

    local function snapshot(): {[string]: number}
        local houses, sockets, prompts = 0, 0, 0
        for _, entry in registered do
            houses += 1
            for name, socket in entry.sockets do
                sockets += 1
                local definition = Contract.Get(name)
                if definition and definition.interact then
                    if socket:FindFirstChild("Game1HouseInteraction") then prompts += 1 end
                    if socket:FindFirstChild("Game1HouseInteractionAlternate") then prompts += 1 end
                end
            end
        end
        return {houses = houses, sockets = sockets, prompts = prompts}
    end

    local function reconcile(): {[string]: number}
        local candidates, repaired, authored = 0, 0, 0
        for _, descendant in Workspace:GetDescendants() do
            if not descendant:IsA("Model") or not Discovery.IsPotentialHouseRoot(descendant) then continue end
            candidates += 1
            if Discovery.IsHouse(descendant) then
                for _, socket in descendant:GetDescendants() do
                    if socket:IsA("Attachment") and Contract.Get(socket.Name) then
                        authored += 1
                    end
                end
            end
            watchRoot(descendant)
            local entry = registered[descendant]
            if not entry or needsRepair(descendant, entry) then
                if entry then clear(descendant) end
                safeRegister(descendant)
                repaired += 1
            end
        end
        local result = snapshot()
        result.candidates = candidates
        result.repaired = repaired
        result.authored = authored
        return result
    end
    reconcileWorld = reconcile

    -- Initial snapshot, followed by model/socket events. No Heartbeat scans.
    local startup = reconcile()
    Workspace.DescendantAdded:Connect(function(descendant)
        if descendant:IsA("Model") then
            seeModel(descendant)
            -- Only authored structural children can establish a house root.
            -- Runtime mounts (chest, lock, fuel, pot) are NOT house edits.
            local parent = descendant.Parent
            if (descendant.Name == "HouseRig" or descendant.Name == "DoorAssembly")
                and parent and parent:IsA("Model") and Discovery.IsPotentialHouseRoot(parent) then
                watchRoot(parent)
                scheduleRefresh(parent)
            end
        elseif descendant:IsA("Attachment") and Contract.Get(descendant.Name) then
            local house = Discovery.OwnerOf(descendant)
            if house then
                watchRoot(house)
                scheduleRefresh(house)
            end
        end
    end)
    Workspace.DescendantRemoving:Connect(function(descendant)
        if descendant:IsA("Attachment") and Contract.Get(descendant.Name) then
            local house = Discovery.OwnerOf(descendant)
            if house then scheduleRefresh(house) end
        end
    end)
    Players.PlayerRemoving:Connect(function(player) cooldown[player] = nil end)
    print(("[game1][house-socket] M666 · manifest r%d · %d house(s) · %d socket(s) · %d prompt(s)")
        :format(Volumes.Revision(), startup.houses, startup.sockets, startup.prompts))
end

return table.freeze(Service)
