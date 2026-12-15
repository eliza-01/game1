--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local WorldShared = Shared:WaitForChild("world")
local Mount = require(script.Parent:WaitForChild("HouseSocketAssetMount"))
local Config = require(WorldShared:WaitForChild("FireplaceMechanicsConfig"))

local BlockProfile = require(WorldShared:WaitForChild("BlockFireProfile"))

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
    fuelInstance: Instance?,
    fireAnchor: Attachment?,
    fire: ParticleEmitter?,
    light: PointLight?, -- fallback only, no authored light present
    potInstance: Instance?,
    potSocket: Attachment?,
    steam: ParticleEmitter?,
    steamAnchor: Attachment?,
    potState: string,
    cookEndsAt: number,
    cookDuration: number,
    cookRevision: number,
    cookOwner: Player?,
}

local states: {[Model]: State} = {}
local feedbackRemote: RemoteEvent? = nil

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
    if player and feedbackRemote then
        feedbackRemote:FireClient(player, payload)
    end
end

local function now(): number
    return Workspace:GetServerTimeNow()
end

local function syncPromptState(state: State)
    local primary = state.primaryPrompt or promptRef(state.socket, "Game1HouseInteraction")
    local alternate = state.alternatePrompt or promptRef(state.socket, "Game1HouseInteractionAlternate")
    state.primaryPrompt, state.alternatePrompt = primary, alternate
    if primary then
        primary.Enabled = false
        if state.fuelStage == "empty" then
            if not state.potInstance or state.potState == "idle" then
                primary.ActionText = "Разжечь огонь"
                primary.Enabled = true
            elseif state.potState == "ready" then
                primary.ActionText = "Забрать блюдо"
                primary.Enabled = true
            else
                primary.ActionText = if state.potState == "cooking" then "Блюдо готовится" else "Камин"
                primary.Enabled = false
            end
        elseif (state.fuelStage == "firewood" or state.fuelStage == "fire") and not state.potInstance then
            primary.ActionText = "Поставить котел"
            primary.Enabled = true
        elseif state.potInstance then
            if state.potState == "idle" then
                primary.ActionText = "Добавить ингредиенты"
                primary.Enabled = true
            elseif state.potState == "ready" then
                primary.ActionText = "Забрать блюдо"
                primary.Enabled = true
            else
                primary.ActionText = "Блюдо готовится"
                primary.Enabled = false
            end
        else
            primary.ActionText = "Камин"
            primary.Enabled = false
        end
    end
    if alternate then
        alternate.ActionText = "Убрать котел"
        alternate.Enabled = state.potInstance ~= nil and state.potState == "idle"
    end
end

local function syncAttributes(state: State)
    local socket = state.socket
    socket:SetAttribute("Game1FireplaceFuelState", state.fuelStage)
    socket:SetAttribute("Game1FireplaceFuelEndsAt", state.fuelEndsAt)
    socket:SetAttribute("Game1FireplaceFuelDuration", state.fuelDuration)
    socket:SetAttribute("Game1FireplacePotPresent", state.potInstance ~= nil)
    socket:SetAttribute("Game1FireplaceCookState", state.potState)
    socket:SetAttribute("Game1FireplaceCookEndsAt", state.cookEndsAt)
    socket:SetAttribute("Game1FireplaceCookDuration", state.cookDuration)
    syncPromptState(state)
    ensureSteam(state, state.potInstance ~= nil and state.fuelStage ~= "empty")
    if state.chimney then state.chimney.Enabled = state.fuelStage ~= "empty" end
end

local function replaceFuel(state: State, slug: string?): boolean
    local replacement: Model? = nil
    if slug and slug ~= "" then
        replacement = Mount.Spawn(slug, state.runtimeFolder, state.socket, nil, state.fuelScale)
        if not replacement then return false end
    end
    if state.fuelInstance then state.fuelInstance:Destroy() end
    state.fuelInstance = replacement
    return true
end

local function transitionToEmpty(state: State, revision: number)
    if states[state.house] ~= state or state.fuelRevision ~= revision then return end
    state.fuelStage = "empty"
    state.fuelEndsAt = 0
    state.fuelDuration = 0
    replaceFuel(state, nil)
    ensureFireVisual(state, false)
    syncAttributes(state)
end

local function transitionToEmbers(state: State, revision: number)
    if states[state.house] ~= state or state.fuelRevision ~= revision then return end
    if state.kind == "campfire" then
        transitionToEmpty(state, revision)
        return
    end
    if not replaceFuel(state, "embers_01") then
        transitionToEmpty(state, revision)
        return
    end
    state.fuelStage = "embers"
    state.fuelDuration = Config.EmbersDurationSeconds
    state.fuelEndsAt = now() + Config.EmbersDurationSeconds
    ensureFireVisual(state, false)
    syncAttributes(state)
    task.delay(Config.EmbersDurationSeconds, function()
        transitionToEmpty(state, revision)
    end)
end

local function startFire(state: State): boolean
    if state.kind == "house" and not replaceFuel(state, "firewood_01") then return false end
    state.fuelRevision += 1
    state.fuelStage = if state.kind == "campfire" then "fire" else "firewood"
    state.fuelDuration = if state.kind == "campfire" then Config.CampfireDurationSeconds else Config.FuelDurationSeconds
    state.fuelEndsAt = now() + state.fuelDuration
    ensureFireVisual(state, true)
    syncAttributes(state)
    local revision = state.fuelRevision
    task.delay(state.fuelDuration, function()
        transitionToEmbers(state, revision)
    end)
    return true
end

local function removePot(state: State)
    if state.potInstance then state.potInstance:Destroy() end
    state.potInstance = nil
    state.potSocket = nil
    if state.steam then state.steam:Destroy(); state.steam = nil end
    if state.steamAnchor then state.steamAnchor:Destroy(); state.steamAnchor = nil end
    state.potState = "idle"
    state.cookEndsAt = 0
    state.cookDuration = 0
    state.cookOwner = nil
    ensureFireVisual(state, state.fuelStage == "fire" or state.fuelStage == "firewood")
    syncAttributes(state)
end

local function placePot(state: State): boolean
    local ownerHeading = if state.kind == "campfire" then state.house:GetPivot().LookVector else nil
    local instance, potSocket = Mount.Spawn("cooking_pot_01", state.runtimeFolder, state.potMountSocket, ownerHeading, state.potScale)
    if not instance or not potSocket then return false end
    state.potInstance = instance
    state.potSocket = potSocket
    state.potState = "idle"
    state.cookEndsAt = 0
    state.cookDuration = 0
    ensureFireVisual(state, state.fuelStage == "fire" or state.fuelStage == "firewood")
    syncAttributes(state)
    return true
end

local function finishCooking(state: State, revision: number)
    if states[state.house] ~= state or state.cookRevision ~= revision then return end
    state.potState = "ready"
    state.cookEndsAt = 0
    state.cookDuration = 0
    syncAttributes(state)
    notify(state.cookOwner, {kind = "toast", text = "Блюдо готово"})
end

local function startCooking(state: State, player: Player)
    state.cookRevision += 1
    state.potState = "cooking"
    state.cookDuration = if state.fuelStage == "embers" then Config.CookingSecondsOnEmbers else Config.CookingSecondsOnFire
    state.cookEndsAt = now() + state.cookDuration
    state.cookOwner = player
    syncAttributes(state)
    local revision = state.cookRevision
    task.delay(state.cookDuration, function()
        finishCooking(state, revision)
    end)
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
        fuelInstance = nil,
        fireAnchor = nil,
        fire = nil,
        light = nil,
        potInstance = nil,
        potSocket = nil,
        steam = nil,
        steamAnchor = nil,
        potState = "idle",
        cookEndsAt = 0,
        cookDuration = 0,
        cookRevision = 0,
        cookOwner = nil,
    }
    states[house] = state
    if generated then table.insert(generated, folder) end
    ensureFireVisual(state, false)
    syncAttributes(state)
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
    states[house] = nil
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
    for _, name in {"Game1FireplaceFuelState", "Game1FireplaceFuelEndsAt", "Game1FireplaceFuelDuration", "Game1FireplacePotPresent", "Game1FireplaceCookState", "Game1FireplaceCookEndsAt", "Game1FireplaceCookDuration"} do
        socket:SetAttribute(name, nil)
    end
end

function Service.Interact(house: Model, player: Player, key: string)
    local state = states[house]
    if not state then return end
    if key == "F" then
        if state.potInstance and state.potState == "idle" then
            removePot(state)
            notify(player, "Котел убран")
        end
        return
    end
    if state.fuelStage == "empty" and (not state.potInstance or state.potState == "idle") then
        if not startFire(state) then
            notify(player, "Дрова недоступны: проверь опубликованный firewood_01")
            return
        end
        notify(player, {kind = "resource", items = {
            {icon = Config.ResourceSpend.Wood.icon, amount = -Config.ResourceSpend.Wood.amount, label = Config.ResourceSpend.Wood.label}
        }})
        notify(player, "Огонь разожжён")
        return
    end
    if (state.fuelStage == "firewood" or state.fuelStage == "fire") and not state.potInstance then
        if placePot(state) then
            notify(player, "Котел установлен")
        else
            notify(player, "Котел недоступен: проверь модель и cooking_pot_socket")
        end
        return
    end
    if state.potInstance then
        if state.potState == "idle" then
            if state.fuelStage == "empty" then
                notify(player, "Нужны дрова или угли")
                return
            end
            startCooking(state, player)
            notify(player, {kind = "resource", items = {
                {icon = Config.ResourceSpend.Carrot.icon, amount = -Config.ResourceSpend.Carrot.amount, label = Config.ResourceSpend.Carrot.label},
                {icon = Config.ResourceSpend.Onion.icon, amount = -Config.ResourceSpend.Onion.amount, label = Config.ResourceSpend.Onion.label},
                {icon = Config.ResourceSpend.Potato.icon, amount = -Config.ResourceSpend.Potato.amount, label = Config.ResourceSpend.Potato.label},
            }})
            notify(player, "Ингредиенты добавлены")
            return
        elseif state.potState == "ready" then
            state.potState = "idle"
            state.cookEndsAt = 0
            state.cookDuration = 0
            state.cookOwner = nil
            syncAttributes(state)
            notify(player, {kind = "resource", items = {{icon = "meal", amount = 1, label = "Блюдо"}}})
            return
        end
    end
end

return table.freeze(Service)
