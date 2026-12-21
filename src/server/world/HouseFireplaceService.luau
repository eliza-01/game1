--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local WorldShared = Shared:WaitForChild("world")
local Mount = require(script.Parent:WaitForChild("HouseSocketAssetMount"))
local Config = require(WorldShared:WaitForChild("FireplaceMechanicsConfig"))

local BlockProfile = require(WorldShared:WaitForChild("BlockFireProfile"))

local WorldAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("WorldInteractionEvents"))
local Book = require(script.Parent:WaitForChild("FireplaceRecipeBook"))
local CookQueue = require(script.Parent:WaitForChild("FireplaceCookQueue"))
local Access = require(script.Parent:WaitForChild("FireplaceCookingAccess"))
local Items = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Inventory = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("ItemInventoryService"))
local Service = {}

type State = {
    house: Model,
    kind: string,
    fuelScale: number,
    potScale: number,
    socket: Attachment,
    potMountSocket: Attachment,
    chimney: ParticleEmitter?,
    visualDiscovered: boolean,
    visualMode: string?,
    fireAuthored: boolean,
    authoredLights: {Light},
    runtimeFolder: Folder,
    primaryPrompt: ProximityPrompt?,
    alternatePrompt: ProximityPrompt?,
    fuelStage: string,
    fuelEndsAt: number,
    fuelDuration: number,
    fuelRevision: number,
    fuelTimer: thread?,
    fuelDueRevision: number?,
    fuelInstance: Instance?,
    fireAnchor: Attachment?,
    fire: ParticleEmitter?,
    light: PointLight?, -- fallback only, no authored light present
    potInstance: Instance?,
    potSocket: Attachment?,
    steam: ParticleEmitter?,
    steamAnchor: Attachment?,
    queue: CookQueue.State,
    cookOwner: Player?,
    pending: boolean,
    cookDue: boolean,
    cookTimer: thread?,
    timerToken: number,
    timerId: string?,
    timerEndsAt: number?,
}

local states: {[Model]: State} = {}
local sources: {[Attachment]: State} = {}
local lastRequests: {[Player]: {[string]: number}} = {}
local offered: {[Player]: {state: State, character: Model?, expiresAt: number}} = {}
local MENU_SECONDS = 60
local feedbackRemote: RemoteEvent? = nil
local cookingRemote: RemoteFunction? = nil
local settleCook: ((State, number) -> ())?
local settleFuel: ((State, number) -> ())?

local function getFrame(socket: Attachment): CFrame
    if socket:IsA("Bone") then return socket.TransformedWorldCFrame end
    return socket.WorldCFrame
end

local function promptRef(socket: Attachment, name: string): ProximityPrompt?
    local prompt = socket:FindFirstChild(name)
    return if prompt and prompt:IsA("ProximityPrompt") then prompt else nil
end

local function fireAnchor(state: State): Attachment
    local existing = state.fireAnchor
    if existing and existing.Parent then return existing end
    local socket = state.socket
    local anchor = Instance.new("Attachment")
    -- Reuse the Fire Tuner / BoneFireController world-up contract. The Fire
    -- uses the Bone HEAD and the active profile world-space offset, emits +Y.
    anchor.Name = "Game1FireDirectionBlock"
    local socketFrame = getFrame(socket)
    anchor.CFrame = socketFrame.Rotation:Inverse()
    anchor:SetAttribute("Game1FireWorldUp", true)
    anchor.Parent = socket
    state.fireAnchor = anchor
    return anchor
end

local function ensureFireVisual(state: State, enabled: boolean)
    local fire = state.fire
    -- Reuse authored Block Fire/native lights from Fire Tuner when present; never
    -- duplicate them. Gameplay mode owns the actual visual preset now.
    if not state.visualDiscovered then
        state.visualDiscovered = true
        -- Only this heat socket, not its fuel models or chimney. Retire old
        -- authored Fire in the runtime copy; preserve its light/anchor.
        local effects = {}
        for _, child in ipairs(state.socket:GetChildren()) do
            table.insert(effects,child)
            if child.ClassName == "Attachment" then
                for _, effect in ipairs(child:GetChildren()) do table.insert(effects,effect) end
            end
        end
        for _, child in ipairs(effects) do
            if child:IsA("Fire") then
                local parent = child.Parent
                child:Destroy()
                if parent and parent.ClassName == "Attachment" and parent ~= state.socket
                    and parent.Name:sub(1,18) == "Game1FireDirection" and #parent:GetChildren() == 0 then parent:Destroy() end
            elseif child:IsA("ParticleEmitter") and child:GetAttribute("Game1BlockFire") == true
                and child.Parent and child.Parent.ClassName == "Attachment" and child.Parent.Name == "Game1FireDirectionBlock" then
                if not state.fire then
                    state.fire = child
                    state.fireAuthored = true
                else
                    child:Destroy()
                end
            elseif child:IsA("Light") then
                table.insert(state.authoredLights,child)
            end
        end
        fire = state.fire
    end
    -- One live emitter: open campfire, fireplace, or reduced house fire under a pot.
    -- Gameplay owns Enabled, and switching profiles does not restart fuel.
    local referenceMode = state.kind == "campfire" and state.potInstance == nil
    local mode = if referenceMode then "campfire" else "fireplace"
    local underHousePot = state.kind == "house" and state.potInstance ~= nil
    local visualMode = if underHousePot then "fireplace_with_pot" else mode
    local lightPreset = if referenceMode then Config.CampfireLight else Config.Light
    local light = state.light
    local function applyLight(target: Light)
        target.Brightness = lightPreset.Brightness
        -- All native Light subclasses expose Range; retain Face / Angle.
        if target:IsA("PointLight") or target:IsA("SpotLight") or target:IsA("SurfaceLight") then
            target.Range = lightPreset.Range
        end
        target.Color = lightPreset.Color
        target.Shadows = lightPreset.Shadows
        target:SetAttribute("Game1GameplayFireEnabled",enabled and lightPreset.Enabled)
        target.Enabled = enabled and lightPreset.Enabled
    end
    for _, authored in ipairs(state.authoredLights) do
        if authored.Parent then applyLight(authored) end
    end
    -- Cold, unauthored sources allocate nothing. Authored visuals are disabled
    -- immediately on registration; keep their identity across all transitions.
    if not enabled and not fire then
        if light then
            light:SetAttribute("Game1GameplayFireEnabled",false)
            light.Enabled = false
        end
        return
    end
    local anchor = if fire then fire.Parent :: Attachment else fireAnchor(state)
    if not fire then
        fire = Instance.new("ParticleEmitter")
        fire.Name = "Game1BlockFire"
        fire.Enabled = false
        state.fire = fire
    end
    if state.visualMode ~= visualMode then
        local firePreset = BlockProfile.load(Workspace,HttpService,mode)
        local texture = BlockProfile.texture(Workspace:GetAttribute(BlockProfile.textureKey)) or BlockProfile.defaultTexture
        BlockProfile.configure(fire,texture)
        local scale = if underHousePot then Config.HousePotFlameScale else 1
        local offset = BlockProfile.apply(fire,firePreset,false,scale)
        anchor:SetAttribute("Game1FireWorldUp",true)
        anchor:SetAttribute("Game1FireOffset",offset)
        anchor.CFrame = getFrame(state.socket).Rotation:Inverse() * CFrame.new(offset)
        state.visualMode = visualMode
    end
    fire:SetAttribute("Game1GameplayFireEnabled",enabled)
    if fire.Parent ~= anchor then fire.Parent = anchor end
    if not enabled then fire:Clear() end
    fire.Enabled = enabled
    if #state.authoredLights > 0 then return end
    if not light then
        if not enabled then return end
        light = Instance.new("PointLight")
        light.Name = if state.kind == "campfire" then "Game1CampfireLight" else "Game1FireplaceLight"
        light:SetAttribute("Game1GameplayFireEnabled",enabled and lightPreset.Enabled)
        light.Enabled = false
        light.Parent = state.socket
        state.light = light
    end
    applyLight(light)
end

local function ensureSteam(state: State, enabled: boolean)
    local socket = state.potSocket
    if not socket or not socket.Parent then return end
    local anchor = state.steamAnchor
    if not anchor or not anchor.Parent then
        anchor = Instance.new("Attachment")
        anchor.Name = "Game1CookingSteamWorldUp"
        anchor.Parent = socket
        state.steamAnchor = anchor
    end
    -- ParticleEmitter.EmissionDirection uses its parent's local axes.
    -- Cancel the actual cooking_pot_socket world rotation, not only the
    -- acceleration, or steam from a tilted pot will shoot sideways.
    anchor.CFrame = getFrame(socket).Rotation:Inverse()
    local steam = state.steam
    if not steam then
        steam = Instance.new("ParticleEmitter")
        steam.Name = "Game1CookingSteam"
        steam.Rate = Config.Steam.Rate
        steam.Lifetime = Config.Steam.Lifetime
        steam.Speed = Config.Steam.Speed
        steam.SpreadAngle = Config.Steam.SpreadAngle
        steam.Acceleration = Config.Steam.Acceleration
        steam.RotSpeed = NumberRange.new(-10, 10)
        steam.Rotation = NumberRange.new(0, 360)
        steam.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(0.65, 0.85),
            NumberSequenceKeypoint.new(1, 1.1),
        })
        steam.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(0.65, 0.55),
            NumberSequenceKeypoint.new(1, 1),
        })
        steam.Color = ColorSequence.new(Color3.fromRGB(220, 223, 227), Color3.fromRGB(246, 246, 246))
        steam.LightEmission = 0
        steam.EmissionDirection = Enum.NormalId.Top
        steam.Parent = anchor
        state.steam = steam
    end
    steam.Enabled = enabled
end

local function notify(player: Player?, payload: any)
    if player and player.Parent == Players and feedbackRemote then
        feedbackRemote:FireClient(player, payload)
    end
end

-- Presentation must never abort a committed ignition/cook/collect.
local function syncFireVisual(state: State, enabled: boolean)
    local ok, reason = pcall(ensureFireVisual, state, enabled)
    if not ok then warn("[game1][fireplace] effect unavailable: " .. tostring(reason)) end
end

local function now(): number
    return Workspace:GetServerTimeNow()
end

local function burning(state: State): boolean
    return state.fuelStage == "fire" or state.fuelStage == "firewood"
end

local function hasHeat(state: State, at: number): boolean
    return burning(state) and state.fuelEndsAt > at
end

local function cookingState(state: State, at: number): string
    if state.queue.activeId then return "cooking" end
    if CookQueue.FirstReady(state.queue) then return "meal_ready" end
    return if hasHeat(state, at) then "ready" else "cold"
end

local function syncPromptState(state: State)
    local primary = state.primaryPrompt or promptRef(state.socket, "Game1HouseInteraction")
    local alternate = state.alternatePrompt or promptRef(state.socket, "Game1HouseInteractionAlternate")
    state.primaryPrompt, state.alternatePrompt = primary, alternate
    if primary then
        local text = "Блюдо готовится"
        local icon: string?, action: string? = nil, nil
        local needsWood = false
        if hasHeat(state, now()) then
            text, icon, action = "Готовить", "Cooking", "cook_menu"
        elseif state.fuelStage == "embers" or state.fuelStage == "empty" then
            text = if state.fuelStage == "embers" then "Подкинуть дров" else "Разжечь огонь"
            local wood = Items.GetBySlug("wood")
            icon = if wood and type(wood.iconKey) == "string" and wood.iconKey ~= "" then wood.iconKey else nil
            needsWood = true
        end
        primary.ActionText = text
        primary:SetAttribute("Game1MobileInteractionIcon", icon)
        primary:SetAttribute("Game1WorldInteractionAction", action)
        primary.Enabled = icon ~= nil or needsWood
    end
    if alternate then
        alternate.Enabled = false
        alternate:SetAttribute("Game1MobileInteractionIcon", nil)
        alternate:SetAttribute("Game1WorldInteractionAction", nil)
    end
end

local function syncAttributes(state: State)
    local socket = state.socket
    socket:SetAttribute("Game1FireplaceFuelState", state.fuelStage)
    socket:SetAttribute("Game1FireplaceFuelEndsAt", state.fuelEndsAt)
    socket:SetAttribute("Game1FireplaceFuelDuration", state.fuelDuration)
    socket:SetAttribute("Game1FireplacePotPresent", state.potInstance ~= nil)
    local at = now()
    local queue = CookQueue.Snapshot(state.queue, at)
    socket:SetAttribute("Game1FireplaceCookState", if queue.activeId then "cooking"
        elseif CookQueue.FirstReady(state.queue) then "ready" else "idle")
    local active = queue.activeId and queue.byRecipe[queue.activeId]
    socket:SetAttribute("Game1FireplaceCookEndsAt", queue.activeEndsAt or 0)
    socket:SetAttribute("Game1FireplaceCookDuration", if active then active.unitSeconds else 0)
    socket:SetAttribute("Game1FireplaceQueueRemainingSeconds", queue.totalRemainingSeconds)
    socket:SetAttribute("Game1FireplaceQueueTotalSeconds", queue.totalSeconds)
    socket:SetAttribute("Game1FireplaceQueueSyncedAt", at)
    socket:SetAttribute("Game1FireplaceQueueActive", queue.activeId ~= nil)
    -- Bump last so a client can refresh a coherent aggregate snapshot.
    socket:SetAttribute("Game1FireplaceQueueRevision", queue.revision)
    syncPromptState(state)
    local steamOk, steamReason = pcall(ensureSteam, state, state.potInstance ~= nil and state.fuelStage ~= "empty")
    if not steamOk then warn("[game1][fireplace] steam unavailable: " .. tostring(steamReason)) end
    if state.chimney then state.chimney.Enabled = state.fuelStage ~= "empty" end
end

local function checkCurrent(player: Player, state: State): string?
    if states[state.house] ~= state or sources[state.socket] ~= state or state.runtimeFolder.Parent ~= state.house
        or not state.potMountSocket:IsDescendantOf(state.house) then return "invalid_source" end
    return Access.Check(player, state.house, state.socket, state.kind)
end

local function ownsCost(player: Player, cost: {[number]: number}): boolean
    for id, quantity in pairs(cost) do
        if Inventory.Count(player, id) < quantity then return false end
    end
    return true
end

local function mutate(state: State, run: () -> string?): (boolean, string?)
    if state.pending then return false, "busy" end
    state.pending = true
    local ok, problem = pcall(run)
    state.pending = false
    if state.cookDue then
        state.cookDue = false
        local settle = settleCook
        if settle then settle(state, now()) end
    end
    local dueFuelRevision = state.fuelDueRevision
    state.fuelDueRevision = nil
    local fuel = settleFuel
    if dueFuelRevision and fuel then task.defer(function() fuel(state, dueFuelRevision) end) end
    if not ok then
        warn("[game1][cooking] " .. tostring(problem))
        return false, "temporarily_unavailable"
    end
    return problem == nil, problem
end

local function setFuelModel(state: State, replacement: Model?)
    if replacement then replacement.Parent = state.runtimeFolder end
    if state.fuelInstance then state.fuelInstance:Destroy() end
    state.fuelInstance = replacement
end

local function cancelFuelTimer(state: State)
    local timer = state.fuelTimer
    state.fuelTimer = nil
    if timer then task.cancel(timer) end
end

local function transitionToEmpty(state: State, revision: number)
    if states[state.house] ~= state or state.fuelRevision ~= revision then return end
    cancelFuelTimer(state)
    state.fuelRevision += 1
    local wasBurning = burning(state)
    state.fuelStage = "empty"
    state.fuelEndsAt = 0
    state.fuelDuration = 0
    setFuelModel(state, nil)
    syncFireVisual(state, false)
    syncAttributes(state)
    if wasBurning then WorldAudio.Emit("fire_extinguish", state.socket) end
end

local armFuelTimer: (State) -> ()
local function transitionToEmbers(state: State, revision: number)
    if states[state.house] ~= state or state.fuelRevision ~= revision then return end
    if state.kind == "campfire" then
        transitionToEmpty(state, revision)
        return
    end
    local embers = Mount.Spawn("embers_01", nil, state.socket, nil, state.fuelScale)
    -- Native asset loading may yield while a player adds fuel. A generation
    -- check prevents the old embers from replacing the newer active source.
    if states[state.house] ~= state or state.fuelRevision ~= revision then
        if embers then embers:Destroy() end
        return
    end
    if not embers then
        transitionToEmpty(state, revision)
        return
    end
    setFuelModel(state, embers)
    state.fuelRevision += 1
    local wasBurning = burning(state)
    state.fuelStage = "embers"
    state.fuelDuration = Config.EmbersDurationSeconds
    state.fuelEndsAt = now() + Config.EmbersDurationSeconds
    syncFireVisual(state, false)
    syncAttributes(state)
    if wasBurning then WorldAudio.Emit("fire_extinguish", state.socket) end
    armFuelTimer(state)
end

armFuelTimer = function(state: State)
    cancelFuelTimer(state)
    local revision = state.fuelRevision
    local stage = state.fuelStage
    if stage == "empty" then return end
    -- Very large legitimate stocks keep their real deadline. A rare daily
    -- checkpoint bounds the engine's one-shot sleep, not the amount of fuel.
    state.fuelTimer = task.delay(math.clamp(state.fuelEndsAt - now(), 0, 24 * 60 * 60), function()
        if states[state.house] ~= state or state.fuelRevision ~= revision or state.fuelStage ~= stage then return end
        state.fuelTimer = nil
        local settle = settleFuel
        if settle then settle(state, revision) end
    end)
end

settleFuel = function(state: State, revision: number)
    if states[state.house] ~= state or state.fuelRevision ~= revision then return end
    if state.pending then state.fuelDueRevision = revision; return end
    if now() < state.fuelEndsAt then
        armFuelTimer(state)
    elseif state.fuelStage == "embers" then
        transitionToEmpty(state, revision)
    elseif burning(state) then
        transitionToEmbers(state, revision)
    end
end

local function fuelDuration(state: State): number
    return if state.kind == "campfire" then Config.CampfireDurationSeconds else Config.FuelDurationSeconds
end

local function woodItem()
    local wood = Items.GetBySlug("wood")
    if wood and wood.kind == "material" and wood.retired ~= true then return wood end
    return nil
end

local function setBurnTime(state: State, amount: number, at: number)
    local alreadyBurning = hasHeat(state, at)
    -- amount / WoodRequired is exactly 1 for the established E charge.
    local duration = fuelDuration(state) * (amount / Config.WoodRequired)
    state.fuelRevision += 1
    state.fuelStage = if state.kind == "campfire" then "fire" else "firewood"
    state.fuelDuration = (if alreadyBurning then state.fuelDuration else 0) + duration
    state.fuelEndsAt = (if alreadyBurning then state.fuelEndsAt else at) + duration
    armFuelTimer(state)
    if not alreadyBurning then
        syncFireVisual(state, true)
        WorldAudio.Emit("fire_ignite", state.socket)
    end
    syncAttributes(state)
end

local function fuelSnapshot(player: Player, state: State)
    local at = now()
    local wood = woodItem()
    local available = if wood then Inventory.Count(player, wood.id) else 0
    local burningNow = hasHeat(state, at)
    local remaining = if burningNow then state.fuelEndsAt - at else 0
    local secondsPerWood = fuelDuration(state) / Config.WoodRequired
    local queueRemaining = CookQueue.Snapshot(state.queue, at).totalRemainingSeconds
    -- Absolute deadlines share a large server clock. Coalesce only floating
    -- roundoff (a few ULP at that clock), not a genuine missing fuel interval.
    local gap = math.max(0, queueRemaining - remaining)
    local clockTolerance = math.max(math.abs(at), queueRemaining, remaining, 1) * 2 ^ -50
    local recommended = math.ceil(math.max(0, gap - clockTolerance) / secondsPerWood)
    return {available = available, remainingSeconds = remaining, secondsPerWood = secondsPerWood,
        recommended = math.min(available, recommended), queueRemainingSeconds = queueRemaining, syncedAt = at,
        burning = burningNow, canAdd = wood ~= nil and available > 0 and not state.pending}
end

local function requestedWood(requested: any, available: number): number?
    if requested == "all" then return available end
    if type(requested) == "number" and requested > 0 and requested < math.huge
        and requested % 1 == 0 then return requested end
    return nil
end

local function addFuel(player: Player, state: State, requested: any, coldOnly: boolean): (boolean, string?)
    local character = player.Character
    local ok, problem = mutate(state, function()
        local wood = woodItem()
        if not wood then return "temporarily_unavailable" end
        local available = Inventory.Count(player, wood.id)
        local amount = requestedWood(requested, available)
        if not amount then return "invalid_quantity" end
        if amount <= 0 or amount > available then return "insufficient_fuel" end
        if coldOnly and state.fuelStage ~= "empty" and state.fuelStage ~= "embers" then return "not_ready" end

        local draft: Model? = nil
        -- A flame's existing fixture can be reused even if its deadline passes
        -- during this request. A cold/embers house instead needs real firewood.
        local oldModel = state.fuelInstance
        if state.kind == "house" and (not burning(state) or not oldModel or oldModel.Parent ~= state.runtimeFolder) then
            draft = Mount.Spawn("firewood_01", nil, state.socket, nil, state.fuelScale)
            if not draft then return "fuel_asset_unavailable" end
        end
        local blocked = if player.Character ~= character then "out_of_range" else checkCurrent(player, state)
        if not blocked and coldOnly and state.fuelStage ~= "empty" and state.fuelStage ~= "embers" then blocked = "not_ready" end
        if blocked then
            if draft then draft:Destroy() end
            return blocked
        end

        -- After a possible load yield, "all" is the current authoritative
        -- stock. The legacy E and the quantity action use the same debit.
        available = Inventory.Count(player, wood.id)
        amount = requestedWood(requested, available)
        if not amount or amount <= 0 or amount > available then
            if draft then draft:Destroy() end
            return "insufficient_fuel"
        end
        local taken, reason = Inventory.Take(player, {[wood.id] = amount})
        if not taken then
            if draft then draft:Destroy() end
            return if reason == "insufficient_items" then "insufficient_fuel" else "temporarily_unavailable"
        end
        if draft then setFuelModel(state, draft) end
        setBurnTime(state, amount, now())
        return nil
    end)
    if ok then
        local settle = settleCook
        if settle then settle(state, now()) end
    end
    return ok, problem
end

local function cancelCookTimer(state: State)
    local timer = state.cookTimer
    state.cookTimer, state.timerId, state.timerEndsAt = nil, nil, nil
    state.timerToken += 1
    if timer then task.cancel(timer) end
end

local function armCookTimer(state: State)
    local id, finishAt = state.queue.activeId, state.queue.activeEndsAt
    if not id and not state.cookTimer then return end
    if state.cookTimer and id == state.timerId and finishAt == state.timerEndsAt then return end
    cancelCookTimer(state)
    if not id or not finishAt then return end

    local token = state.timerToken
    state.timerId, state.timerEndsAt = id, finishAt
    state.cookTimer = task.delay(math.max(0, finishAt - now()), function()
        if states[state.house] ~= state or state.timerToken ~= token then return end
        state.cookTimer, state.timerId, state.timerEndsAt = nil, nil, nil
        local settle = settleCook
        if settle then settle(state, now()) end
    end)
end

local function discardPot(state: State)
    if state.steam then state.steam:Destroy() end
    if state.steamAnchor then state.steamAnchor:Destroy() end
    if state.potInstance then state.potInstance:Destroy() end
    state.potInstance, state.potSocket = nil, nil
    state.steam, state.steamAnchor = nil, nil
    syncFireVisual(state, hasHeat(state, now()))
end

-- No advancement from another coroutine while a world/inventory mutation
-- is committing. A due timer is settled after the lock is released.
settleCook = function(state: State, at: number)
    if states[state.house] ~= state then return end
    if state.pending then state.cookDue = true; return end
    local ready = CookQueue.Complete(state.queue, at)
    local started = if hasHeat(state, at) then CookQueue.Begin(state.queue, at) else nil
    armCookTimer(state)
    if ready or started then syncAttributes(state) end
    if ready then
        WorldAudio.Emit("cook_ready", state.potMountSocket)
        if not CookQueue.HasOutstanding(state.queue) then
            notify(state.cookOwner, {kind = "all_meals_ready"})
        else
            local recipe = Book.Resolve(ready)
            if recipe then
                notify(state.cookOwner, {kind = "meal_ready", itemId = recipe.result.itemId})
            end
        end
    end
    if started then WorldAudio.Emit("cook_start", state.potMountSocket) end
end

function Service.SetFeedbackRemote(remote: RemoteEvent)
    feedbackRemote = remote
end

local function register(house: Model, socket: Attachment, potSocket: Attachment, kind: string, generated: {Instance}?)
    if states[house] then return end
    local slug = house:GetAttribute("Game1RealEstateSlug")
    local scales = if kind == "house" and type(slug) == "string" then Config.HouseAttachmentScales[slug] else nil
    local folder = Instance.new("Folder")
    folder.Name = "Game1FireplaceRuntime"
    folder.Parent = house
    local state: State = {
        house = house,
        kind = kind,
        fuelScale = if scales then scales.FuelScale else 1,
        potScale = if scales then scales.PotScale else 1,
        socket = socket,
        potMountSocket = potSocket,
        chimney = nil,
        visualDiscovered = false,
        visualMode = nil,
        fireAuthored = false,
        authoredLights = {},
        runtimeFolder = folder,
        primaryPrompt = nil,
        alternatePrompt = nil,
        fuelStage = "empty",
        fuelEndsAt = 0,
        fuelDuration = 0,
        fuelRevision = 0,
        fuelTimer = nil,
        fuelDueRevision = nil,
        fuelInstance = nil,
        fireAnchor = nil,
        fire = nil,
        light = nil,
        potInstance = nil,
        potSocket = nil,
        steam = nil,
        steamAnchor = nil,
        queue = CookQueue.New(),
        cookOwner = nil,
        pending = false,
        cookDue = false,
        cookTimer = nil,
        timerToken = 0,
        timerId = nil,
        timerEndsAt = nil,
    }
    states[house], sources[socket] = state, state
    if generated then table.insert(generated, folder) end
    syncFireVisual(state, false)
    syncAttributes(state)
    WorldAudio.SetFireSource(socket, true)
end

function Service.Register(house: Model, socket: Attachment, generated: {Instance}?)
    register(house, socket, socket, "house", generated)
end

function Service.RegisterCampfire(model: Model, fireSocket: Attachment, cookingSocket: Attachment)
    register(model, fireSocket, cookingSocket, "campfire", nil)
end

function Service.BindChimney(house: Model, emitter: ParticleEmitter)
    local state = states[house]
    if not state then
        emitter.Enabled = false
        return
    end
    state.chimney = emitter
    emitter.Enabled = state.fuelStage ~= "empty"
end

function Service.BindPrompts(house: Model, socket: Attachment, primary: ProximityPrompt?, alternate: ProximityPrompt?)
    local state = states[house]
    if not state or state.socket ~= socket then return end
    state.primaryPrompt = primary
    state.alternatePrompt = alternate
    syncPromptState(state)
end

function Service.Unregister(house: Model)
    local state = states[house]
    if not state then return end
    states[house], sources[state.socket] = nil, nil
    cancelFuelTimer(state)
    cancelCookTimer(state)
    WorldAudio.SetFireSource(state.socket, false)
    if state.steam then state.steam:Destroy() end
    if state.steamAnchor then state.steamAnchor:Destroy() end
    if state.fireAuthored and state.fire then
        state.fire:SetAttribute("Game1GameplayFireEnabled",false)
        state.fire.Enabled = false
        state.fire:Clear()
    end
    for _, light in ipairs(state.authoredLights) do
        if light.Parent then
            light:SetAttribute("Game1GameplayFireEnabled",false)
            light.Enabled = false
        end
    end
    if state.light then state.light:Destroy() end
    if state.fireAnchor then state.fireAnchor:Destroy() end
    if state.runtimeFolder then state.runtimeFolder:Destroy() end
    local socket = state.socket
    for _, name in {"Game1FireplaceFuelState", "Game1FireplaceFuelEndsAt", "Game1FireplaceFuelDuration", "Game1FireplacePotPresent", "Game1FireplaceCookState", "Game1FireplaceCookEndsAt", "Game1FireplaceCookDuration",
        "Game1FireplaceQueueRemainingSeconds", "Game1FireplaceQueueTotalSeconds", "Game1FireplaceQueueSyncedAt",
        "Game1FireplaceQueueActive", "Game1FireplaceQueueRevision"} do
        socket:SetAttribute(name, nil)
    end
end

local function enqueue(player: Player, state: State, recipe: any, character: Model?): string?
    if not ownsCost(player, recipe.cost) then return "insufficient_ingredients" end
    local draft: Model?, steamSocket: Attachment? = nil, nil
    local previousPot = state.potInstance
    if not previousPot or previousPot.Parent ~= state.runtimeFolder or not state.potSocket
        or not state.potSocket:IsDescendantOf(previousPot) then
        local heading = if state.kind == "campfire" then state.house:GetPivot().LookVector else nil
        draft, steamSocket = Mount.Spawn("cooking_pot_01", nil, state.potMountSocket, heading, state.potScale)
        if not draft or not steamSocket or not steamSocket:IsDescendantOf(draft) then
            if draft then draft:Destroy() end
            return "temporarily_unavailable"
        end
    end

    -- The trusted asset load may yield. Verify the exact actor, lease and
    -- remaining heat again immediately before the canonical stack debit.
    local problem = if player.Character ~= character then "out_of_range" else checkCurrent(player, state)
    if not problem and state.cookOwner and state.cookOwner ~= player then problem = "not_owner" end
    if not problem and not hasHeat(state, now()) then problem = "not_ready" end
    if not problem then
        local taken, reason = Inventory.Take(player, recipe.cost)
        if not taken then
            problem = if reason == "insufficient_items" or reason == "owned_items_locked"
                then "insufficient_ingredients" else "temporarily_unavailable"
        end
    end
    if problem then
        if draft then draft:Destroy() end
        return problem
    end
    state.cookOwner = player
    CookQueue.Add(state.queue, recipe.id, Config.CookingSecondsOnFire)
    if draft and steamSocket then
        if previousPot and previousPot.Parent == state.runtimeFolder then previousPot:Destroy() end
        draft.Parent = state.runtimeFolder
        state.potInstance, state.potSocket = draft, steamSocket
        syncFireVisual(state, hasHeat(state, now()))
        WorldAudio.Emit("pot_place", state.potMountSocket)
    end
    return nil
end

local function collect(player: Player, state: State, recipe: any?): string?
    if state.cookOwner ~= player then return "not_owner" end
    local readyCounts: {[string]: number} = {}
    if recipe then
        local ready = CookQueue.Ready(state.queue, recipe.id)
        if ready > 0 then readyCounts[recipe.id] = ready end
    else
        for id in pairs(state.queue.rows) do
            local ready = CookQueue.Ready(state.queue, id)
            if ready > 0 then readyCounts[id] = ready end
        end
    end
    if next(readyCounts) == nil then return "not_ready" end

    -- One canonical plan, one receipt. A full bag must reject every ready
    -- portion rather than partially empty the pot or consume its active job.
    local result: {[number]: number} = {}
    for id, ready in pairs(readyCounts) do
        local row = Book.Resolve(id)
        if not row then return "temporarily_unavailable" end
        for itemId, count in pairs(row.grant) do
            result[itemId] = (result[itemId] or 0) + ready * count
        end
    end
    local granted, reason = Inventory.Grant(player, result, true)
    if not granted then return reason or "temporarily_unavailable" end
    for id, ready in pairs(readyCounts) do
        CookQueue.Collect(state.queue, id, ready)
    end
    if next(state.queue.rows) == nil then
        state.cookOwner = nil
        discardPot(state)
    end
    WorldAudio.Emit("meal_collect", state.potMountSocket)
    return nil
end

local operations: {[string]: boolean} = table.freeze({
    inspect = true, cook = true, prioritize = true, collect = true, collect_all = true,
    inspect_fuel = true, add_fuel = true,
})
local function request(player: Player, operation: any, socket: any, recipeId: any): any
    if type(operation) ~= "string" or not operations[operation] then return {ok = false, error = "invalid_recipe"} end
    if typeof(socket) ~= "Instance" or not socket:IsA("Attachment") then return {ok = false, error = "invalid_source"} end
    local state = sources[socket]
    if not state then return {ok = false, error = "invalid_source"} end
    local failure = checkCurrent(player, state)
    if failure then return {ok = false, error = failure} end

    local requestAt = os.clock()
    local previous = lastRequests[player]
    if not previous then previous = {}; lastRequests[player] = previous end
    local last = previous[operation]
    if last and requestAt - last < 0.15 then return {ok = false, error = "rate_limited"} end
    previous[operation] = requestAt

    if not Inventory.IsTransactionalAvailable() then
        return {ok = false, error = "temporarily_unavailable"}
    end
    if operation == "inspect_fuel" then
        return {ok = true, fuel = fuelSnapshot(player, state)}
    elseif operation == "add_fuel" then
        local ok, problem = addFuel(player, state, recipeId, false)
        if not ok then
            local invalid = checkCurrent(player, state)
            if invalid then return {ok = false, error = invalid} end
        end
        return {ok = ok, error = problem, fuel = fuelSnapshot(player, state)}
    end
    if state.cookOwner and state.cookOwner ~= player then
        -- A shared fire can be fueled by another visitor, but the queue and
        -- contents of their bag are not offered to that visitor.
        return {ok = false, error = "busy", canCook = false}
    end
    local settle = settleCook
    if settle then settle(state, now()) end
    local function snapshot(ok: boolean, problem: string?)
        local at = now()
        return {ok = ok, error = problem, state = cookingState(state, at),
            canCook = hasHeat(state, at) and not state.pending, queue = CookQueue.Snapshot(state.queue, at),
            recipes = Book.List(function(itemId) return Inventory.Count(player, itemId) end)}
    end
    if operation == "inspect" then
        offered[player] = {state = state, character = player.Character, expiresAt = requestAt + MENU_SECONDS}
        return snapshot(true)
    end
    local offer = offered[player]
    if not offer or offer.state ~= state or offer.character ~= player.Character or requestAt > offer.expiresAt then
        -- Client can explicitly refresh/reopen; do not make a stale lease look
        -- like a successful state update that re-enables actions.
        return {ok = false, error = "not_ready"}
    end
    local collectAll = operation == "collect_all"
    local recipe = if collectAll then nil else Book.Resolve(recipeId)
    if (collectAll and recipeId ~= nil) or (not collectAll and not recipe) then
        return snapshot(false, "invalid_recipe")
    end
    local pickup = collectAll or operation == "collect"
    if not pickup and not hasHeat(state, now()) then return snapshot(false, "not_ready") end
    local ok, problem = mutate(state, function()
        if pickup then return collect(player, state, recipe) end
        if not recipe then return "invalid_recipe" end
        if operation == "cook" then
            return enqueue(player, state, recipe, offer.character)
        end
        if state.cookOwner ~= player then return "not_owner" end
        if not CookQueue.HasWork(state.queue, recipe.id) then return "not_ready" end
        if CookQueue.Prioritize(state.queue, recipe.id, now()) then
            WorldAudio.Emit("cook_start", state.potMountSocket)
        end
        return nil
    end)
    if not ok then
        local invalid = checkCurrent(player, state)
        return if invalid then {ok = false, error = invalid} else snapshot(false, problem)
    end
    offer.expiresAt = requestAt + MENU_SECONDS
    if settle then settle(state, now()) end
    syncAttributes(state)
    return snapshot(true)
end

function Service.StartCookingRemote(folder: Instance)
    if cookingRemote then return end
    local remote = folder:FindFirstChild("CampfireCookingRequest") or Instance.new("RemoteFunction")
    if not remote:IsA("RemoteFunction") then
        warn("[game1][cooking] invalid CampfireCookingRequest")
        return
    end
    remote.Name = "CampfireCookingRequest"
    remote.OnServerInvoke = request
    remote.Parent = folder
    cookingRemote = remote
    Players.PlayerRemoving:Connect(function(player)
        lastRequests[player], offered[player] = nil, nil
        for _, state in pairs(states) do
            -- Session-owned inventory is removed on leave. Release the shared
            -- stove without turning another player's paid dish into free loot.
            if state.cookOwner == player then
                cancelCookTimer(state)
                CookQueue.Clear(state.queue)
                state.cookOwner = nil
                discardPot(state)
                syncAttributes(state)
            end
        end
    end)
end

function Service.Interact(house: Model, player: Player, key: string)
    local state = states[house]
    if not state or key ~= "E" or state.pending then return end -- F intentionally unavailable
    local problem = checkCurrent(player, state)
    if problem then
        if problem == "not_owner" then notify(player, "Только хозяин может пользоваться этим очагом") end
        return
    end
    if not Inventory.IsTransactionalAvailable() then
        notify(player, "Инвентарь временно недоступен")
        return
    end
    -- Hot E only opens the local recipe menu. Cold E remains available
    -- with a pot, a paused queue or ready portions; F is local Info.
    if state.fuelStage ~= "empty" and state.fuelStage ~= "embers" then return end
    local ok, fuelProblem = addFuel(player, state, Config.WoodRequired, true)
    if ok then
        notify(player, "Огонь разожжён")
    elseif fuelProblem == "insufficient_fuel" then
        notify(player, "Не хватает дров")
    elseif fuelProblem == "fuel_asset_unavailable" then
        notify(player, "Дрова недоступны: проверь опубликованный firewood_01")
    elseif fuelProblem == "temporarily_unavailable" then
        notify(player, "Инвентарь временно недоступен")
    end
end

return table.freeze(Service)
