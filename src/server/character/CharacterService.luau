local PlayerSpatialIndex = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("PlayerSpatialIndex"))
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local CharacterMovementConfig = require(CharacterShared:WaitForChild("CharacterMovementConfig"))
local SwimmingContact = require(CharacterShared:WaitForChild("SurfaceSwimmingContact"))

local CharacterCameraSync = require(script.Parent:WaitForChild("CharacterCameraSync"))
local CharacterCreationGateway = require(script.Parent:WaitForChild("CharacterCreationGateway"))
local CharacterCreationProfileStore = require(script.Parent:WaitForChild("CharacterCreationProfileStore"))
local CharacterCreationAppearanceService = require(script.Parent:WaitForChild("CharacterCreationAppearanceService"))
local AssetWarmService = require(script.Parent:WaitForChild("CharacterCreationAssetWarmService"))
local CharacterCreationPreviewService = require(script.Parent:WaitForChild("CharacterCreationPreviewService"))
local CharacterCreationStreamingService = require(script.Parent:WaitForChild("CharacterCreationStreamingService"))
local GameOptions = require(Shared:WaitForChild("GameOptions"))
local CharacterRigService = require(script.Parent:WaitForChild("CharacterRigService"))
local Destination = require(script.Parent:WaitForChild("CharacterDestination"))
local RespawnEquipment = require(script.Parent:WaitForChild("CharacterRespawnEquipment"))
local VoidRecovery = require(script.Parent:WaitForChild("CharacterVoidRecovery"))
local CharacterStatsService = require(script.Parent:WaitForChild("CharacterStatsService"))
local Progression = require(script.Parent:WaitForChild("CharacterProgressionService"))
local GameplayTestLoadout = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestLoadout"))
local CombatRoot = script.Parent.Parent:WaitForChild("combat")
local EntityHitboxService = require(CombatRoot:WaitForChild("EntityHitboxService"))
local DeathLifecycleService = require(CombatRoot:WaitForChild("DeathLifecycleService"))
local StudioEconomyMode = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("StudioEconomyMode"))
local WeaponEquipService = require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponEquipService"))

local SpawnAssets = require(script.Parent:WaitForChild("CharacterSpawnAssets"))
local SpawnProfile = require(script.Parent:WaitForChild("CharacterSpawnProfile"))

local CharacterService = {}
local started = false
local spawning: { [Player]: boolean } = {}
local deathContexts: { [Player]: any } = {}
local creationSelections: {[Player]: any} = {}
local createCharacter
type DeathReturn = { previous: Model, destination: string }

local function destroyPreviousCharacter(player: Player)
    local previous = player.Character
    if previous then
        EntityHitboxService.Detach(previous)
        player.Character = nil
        PlayerSpatialIndex.Invalidate()
        previous:Destroy()
    end
end

local function beginPlayerDeathIdle(player: Player, reportedCharacter: Model?)
    local context = deathContexts[player]
    if not context then
        return
    end
    local character = context.character
    if reportedCharacter ~= character or not character.Parent or player.Character ~= character or tostring(character:GetAttribute("LifeState") or "") ~= "Dying" then
        return
    end
    if character:GetAttribute("DeathIdleLifecycleStarted") == true then
        return
    end
    local lifecycleStarted = DeathLifecycleService.BeginDeathIdle(character, context.navigationRoot, context.visual, function(expiredCharacter: Model)
        -- Players stay at the terminal death pose above ground and do not
        -- auto-respawn; wait for the explicit respawn choice.
        if player.Parent == Players and player.Character == expiredCharacter then
            deathContexts[player] = nil
            expiredCharacter:SetAttribute("ReturnToTownAvailable", true)
        end
    end, { sink = false })
    assert(lifecycleStarted, "DeathIdle lifecycle must start exactly once after the player terminal Death pose")
    character:SetAttribute("DeathIdleLifecycleStarted", true)
    if not GameplayTestLoadout.Get(player) then
        local disconnect = Destination.WatchHome(player, function(available)
            if player.Character == character then character:SetAttribute("ReturnHomeAvailable", available) end
        end)
        character.Destroying:Once(disconnect)
    end
    character:SetAttribute("ReturnToTownAvailable", true)
end

local function canReturn(player: Player, previous: Model?): boolean
    return player.Parent == Players and previous ~= nil and previous.Parent ~= nil
        and player.Character == previous and previous:GetAttribute("LifeState") == "DeathIdle"
        and previous:GetAttribute("ReturnToTownAvailable") == true
end

createCharacter = function(player: Player, requestedArchetypeId: string?, reviveOnSpawn: boolean?, appearance: any?, spawnOverride: CFrame?,
    deathReturn: DeathReturn?, firstWorldArrival: boolean?): (Model?, string?)
    if spawning[player] then
        return nil
    end
    spawning[player] = true

    local row, assetId, archetype, label, requestedArchetype, race, gender = SpawnAssets.Select(requestedArchetypeId)
    if not assetId then
        player:SetAttribute("CharacterLoadError", "No ready v2 character: " .. tostring(label))
        spawning[player] = nil
        return nil
    end

    local template: Model?
    local loadError: string? = nil
    local temporaryTemplate = false
    local picked = appearance or creationSelections[player]
    if picked then
        local recipe, checked, problem = CharacterCreationAppearanceService.Resolve(archetype, picked)
        if not recipe then
            player:SetAttribute("CharacterLoadError", problem or "invalid appearance")
            spawning[player] = nil
            return nil
        end
        local ok, result = SpawnAssets.Build(recipe)
        if not ok then loadError = tostring(result)
        else template = result; temporaryTemplate = true end
    else
        template, loadError = SpawnAssets.TemplateFor(row)
    end
    if not template then
        player:SetAttribute("CharacterLoadError", loadError or ("Cannot load character: " .. archetype))
        warn("[game1] character spawn cancelled; previous character preserved", archetype)
        spawning[player] = nil
        return nil
    end
    player:SetAttribute("CharacterLoadError", nil)

    local equipmentPlan
    if deathReturn then
        local previous, destination = deathReturn.previous, deathReturn.destination
        local testMode = GameplayTestLoadout.Get(player) ~= nil
        local function reject(reason)
            if temporaryTemplate then template:Destroy() end
            spawning[player] = nil
            return nil, reason
        end
        if not canReturn(player, previous) then return reject("unavailable") end
        if testMode and destination ~= "square" then return reject("destination_unavailable") end
        local ok, plan, problem = pcall(RespawnEquipment.Prepare, player, previous, testMode)
        if not ok or not plan then
            warn("[game1][respawn] equipment not ready for " .. player.Name .. ": " .. tostring(if ok then problem else plan))
            return reject("retry")
        end
        -- The Studio inventory refresh or an asset load may have yielded.
        if not canReturn(player, previous) or testMode ~= (GameplayTestLoadout.Get(player) ~= nil) then
            return reject("unavailable")
        end
        if not testMode then
            local frame, reason = Destination.Resolve(player, previous, destination)
            if not frame then return reject(reason) end
            spawnOverride = frame
        end
        equipmentPlan = plan
    end

    local character = Instance.new("Model")
    character.Name = player.Name
    character:SetAttribute("CharacterArchetype", archetype)
    character:SetAttribute("CharacterDisplayName", label)
    character:SetAttribute("CharacterRace", race or "")
    character:SetAttribute("CharacterGender", gender or "")
    character:SetAttribute("CharacterSkeletonSignature", if row and row.skeleton then tostring(row.skeleton.signature or "") else "")
    character:SetAttribute("AnimationProfileId", archetype)
    if row and row.assembly and row.assembly.rig then
        character:SetAttribute("CharacterRigAssetId", tostring(row.assembly.rig.asset_id))
        character:SetAttribute("CharacterRigRevision", row.assembly.rig.revision)
    end
    character:SetAttribute("AnimationWeaponSet", "hands")
    character:SetAttribute("RequestedCharacterArchetype", requestedArchetype or "")
    character:SetAttribute("UsingBootstrapVisual", archetype == "bootstrap")
    character:SetAttribute("CharacterOwnerUserId", player.UserId)
    character:SetAttribute("CustomCharacter", true)
    character:SetAttribute("AnimationMovementMode", "Run")
    character:SetAttribute("AnimationMovementDirection", "Forward")
    character:SetAttribute("MovementState", "Idle")
    character:SetAttribute("InCombat", false)
    character:SetAttribute("CombatState", "Peace")
    character:SetAttribute("CombatUntilServerTime", 0)
    character:SetAttribute("MovementController", "ControllerManager")
    character:SetAttribute("VisualController", "AnimationController")
    CharacterStatsService.Initialize(character, Progression.LevelForPlayer(player))
    if reviveOnSpawn == true then
        -- Death respawn starts at full stats, but stays non-interactive until the
        -- owning client finishes the authored revive presentation. Movement, combat
        -- and monster targeting all already key off LifeState == Alive.
        character:SetAttribute("LifeState", "Reviving")
        character:SetAttribute("Damageable", false)
        character:SetAttribute("RevivePending", true)
    end

    GameplayTestLoadout.Mark(player, character)
    local testFrame = if GameplayTestLoadout.Get(player) then GameplayTestLoadout.Origin() else nil
    local rig = CharacterRigService.Build(character, testFrame or spawnOverride or CharacterRigService.SpawnCFrame(player), template, row == nil)
    if temporaryTemplate then template:Destroy() end
    if not rig then
        character:Destroy()
        spawning[player] = nil
        return nil
    end

    local hitboxes = EntityHitboxService.Attach(character, rig.visual)
    if hitboxes.count <= 0 then
        EntityHitboxService.Detach(character)
        character:Destroy()
        player:SetAttribute("CharacterLoadError", hitboxes.error)
        spawning[player] = nil
        return nil
    end
    if equipmentPlan and equipmentPlan.kind ~= "test" then
        -- Commit equipment on the new rig before it is exposed to clients.
        local ok, equipped, problem = pcall(RespawnEquipment.Apply, character, equipmentPlan)
        if not ok or not equipped then
            warn("[game1][respawn] equipment projection failed for " .. player.Name .. ": "
                .. tostring(if ok then problem else equipped))
            EntityHitboxService.Detach(character)
            character:Destroy()
            spawning[player] = nil
            return nil, "retry"
        end
    end
    if player.Parent ~= Players then
        EntityHitboxService.Detach(character)
        character:Destroy()
        spawning[player] = nil
        return nil
    end
    local profileReady, handoff = SpawnProfile.Prepare(player, character, firstWorldArrival, testFrame)
    if not profileReady then
        EntityHitboxService.Detach(character)
        character:Destroy()
        spawning[player] = nil
        warn("[game1][profile-gameplay] " .. tostring(handoff))
        return nil, "profile_gameplay_unavailable"
    end
    destroyPreviousCharacter(player)
    player:SetAttribute("SelectedCharacterArchetype", if archetype ~= "bootstrap" then archetype else "")
    character.Parent = Workspace
    CharacterRigService.Finish(rig)
    SpawnProfile.BindStudioOwner(player, character)
    player.Character = character
    PlayerSpatialIndex.Invalidate()
    Progression.Attach(player, character)
    SpawnProfile.Entered(player, character, handoff)
    if appearance then creationSelections[player] = appearance end
    require(script.Parent:WaitForChild("FaceEmotionService")).Bind(character)
    if not equipmentPlan or equipmentPlan.kind == "test" then
        if StudioEconomyMode.Enabled then
            WeaponEquipService.Unequip(character, true)
        elseif GameplayTestLoadout.Get(player) then
            local ok, reason = GameplayTestLoadout.Apply(player, character)
            if not ok then warn("[game1][gameplay-test] " .. tostring(reason)) end
        elseif StudioEconomyMode.SessionOwned then
            if not character:GetAttribute("EquippedItemInstanceId") then WeaponEquipService.Unequip(character, true) end
        else
            WeaponEquipService.EquipStartup(character)
        end
    end
    WeaponEquipService.InitializeEquipmentAudio(character)

    pcall(function()
        rig.navigationRoot:SetNetworkOwner(player)
    end)

    character:GetAttributeChangedSignal("LifeState"):Connect(function()
        if character:GetAttribute("LifeState") ~= "Dying" or character:GetAttribute("DeathPhysicsLocked") == true then
            return
        end
        character:SetAttribute("DeathInWater", SwimmingContact.IsSwimming(character))
        character:SetAttribute("DeathPhysicsLocked", true)
        rig.controllerManager.MovingDirection = Vector3.zero
        rig.navigationRoot.AssemblyLinearVelocity = Vector3.zero
        rig.navigationRoot.AssemblyAngularVelocity = Vector3.zero
        pcall(function()
            rig.navigationRoot:SetNetworkOwner(nil)
        end)
        rig.navigationRoot.Anchored = true
        deathContexts[player] = {
            character = character,
            navigationRoot = rig.navigationRoot,
            visual = rig.visual,
        }

        -- The owning client evaluates Player.Character animation. It reports the
        -- single authoritative presentation edge: Death reached its final authored
        -- pose and is now frozen. Only then does the server start the 5s DeathIdle.
    end)

    character.Destroying:Connect(function()
        EntityHitboxService.Detach(character)
        DeathLifecycleService.Cancel(character)
        if deathContexts[player] and deathContexts[player].character == character then
            deathContexts[player] = nil
        end
    end)

    VoidRecovery.Watch(player, character, testFrame)
    spawning[player] = nil
    print(("[game1] character ready: %s · %s · asset %d · hitboxes %d · visual root %s")
        :format(
            player.Name,
            archetype,
            assetId,
            hitboxes.count,
            tostring(character:GetAttribute("VisualRootSource"))
        ))
    return character
end

function CharacterService.IsAvailable(archetypeId: string): boolean
    return SpawnAssets.IsAvailable(archetypeId)
end

function CharacterService.ListAvailable(): { any }
    return SpawnAssets.ListAvailable()
end

function CharacterService.Respawn(player: Player, archetypeId: string?, spawnOverride: CFrame?): Model?
    if player.Parent ~= Players then
        return nil
    end
    -- Legacy Test Loadout and other spawn callers must not bypass the
    -- create -> select -> enter-world lifecycle when Character Creation is on.
    if player:GetAttribute("CharacterCreationPending") == true
        or (GameOptions.CharacterCreationSettings().enabled == true
            and player:GetAttribute("CharacterCreationStatus") ~= "world") then
        return nil
    end
    local requested = tostring(archetypeId or "")
    if requested ~= "" and not CharacterService.IsAvailable(requested) then
        return nil
    end
    return createCharacter(player, requested, nil, nil, spawnOverride)
end

function CharacterService.ReturnToTown(player: Player, requestedDestination: any?, expectedCharacter: any?): (boolean, string?)
    local character = player.Character
    -- Preserve the existing no-argument town request for local/older callers.
    local destination = "square"
    if requestedDestination ~= nil or expectedCharacter ~= nil then
        if (requestedDestination ~= "square" and requestedDestination ~= "home") or expectedCharacter ~= character then
            return false, "unavailable"
        end
        destination = requestedDestination
    end
    if not character or not canReturn(player, character) then return false, "unavailable" end
    local requested = tostring(player:GetAttribute("SelectedCharacterArchetype") or "")
    local restored, reason = createCharacter(player, requested, true, nil, nil, { previous = character, destination = destination })
    return if restored then true else false, if restored then nil else reason or "retry"
end

local function finishRevive(player: Player, reportedCharacter: Model?, visualReady: boolean?)
    local character = player.Character
    if not character or character ~= reportedCharacter or not character.Parent then
        return
    end
    if tostring(character:GetAttribute("LifeState") or "") ~= "Reviving"
        or character:GetAttribute("RevivePending") ~= true
    then
        return
    end
    if visualReady ~= true then
        warn("[game1][animation-life] revive visual unavailable; releasing gameplay: " .. character.Name)
    end
    character:SetAttribute("RevivePending", false)
    character:SetAttribute("HP", math.max(0, tonumber(character:GetAttribute("MaxHP")) or 0))
    character:SetAttribute("Damageable", true)
    character:SetAttribute("LifeState", "Alive")
end

function CharacterService.Start()
    if started then
        return
    end
    started = true
    Players.CharacterAutoLoads = false
    Progression.Start()
    local creationSettings = GameOptions.CharacterCreationSettings()
    VoidRecovery.Start(function(player: Player)
        return player.Parent == Players and not spawning[player]
            and player:GetAttribute("CharacterCreationPending") ~= true
            and (creationSettings.enabled ~= true or player:GetAttribute("CharacterCreationStatus") == "world")
    end, function(player: Player, fallen: Model)
        local archetype = tostring(fallen:GetAttribute("CharacterArchetype") or player:GetAttribute("SelectedCharacterArchetype") or "")
        local weapon = tostring(fallen:GetAttribute("EquippedWeaponSlug") or "")
        local isTest = GameplayTestLoadout.Get(player) ~= nil
        local replacement = CharacterService.Respawn(player, archetype)
        if not replacement then return false end
        if not isTest and not StudioEconomyMode.Enabled and not StudioEconomyMode.SessionOwned then
            -- Preserve the selected weapon; the test path reapplies its full transient loadout.
            if weapon == "" then WeaponEquipService.Unequip(replacement, true)
            elseif replacement:GetAttribute("EquippedWeaponSlug") ~= weapon then WeaponEquipService.Equip(replacement, weapon, nil, nil, true) end
        end
        print("[game1][void-recovery] restored " .. player.Name)
        return true
    end)

    local remotes = ReplicatedStorage:FindFirstChild("Game1Remotes") or Instance.new("Folder")
    remotes.Name = "Game1Remotes"
    remotes.Parent = ReplicatedStorage
    CharacterCameraSync.Start(remotes)
    local deathTerminalReached = remotes:FindFirstChild("DeathTerminalReached") or Instance.new("RemoteEvent")
    deathTerminalReached.Name = "DeathTerminalReached"
    deathTerminalReached.Parent = remotes
    deathTerminalReached.OnServerEvent:Connect(beginPlayerDeathIdle)

    local returnToTown = remotes:FindFirstChild("ReturnToTown") or Instance.new("RemoteFunction")
    returnToTown.Name = "ReturnToTown"
    returnToTown.Parent = remotes
    returnToTown.OnServerInvoke = function(player: Player, destination: any?, expectedCharacter: any?)
        return CharacterService.ReturnToTown(player, destination, expectedCharacter)
    end

    local reviveAnimationFinished = remotes:FindFirstChild("ReviveAnimationFinished") or Instance.new("RemoteEvent")
    reviveAnimationFinished.Name = "ReviveAnimationFinished"
    reviveAnimationFinished.Parent = remotes
    reviveAnimationFinished.OnServerEvent:Connect(finishRevive)

    local preview = CharacterCreationPreviewService.new(SpawnAssets.GetComponent)
    local creation = CharacterCreationGateway.new(
        creationSettings.enabled == true,
        CharacterService.IsAvailable,
        function(player: Player, archetype: string, selected: any?, location: CFrame?): Model?
            return createCharacter(player, archetype, nil, selected, location, nil, true)
        end,
        function(archetype: string, selection: any, savedProfile: boolean?): (any?, string?)
            local recipe, checked, reason = CharacterCreationAppearanceService.Resolve(archetype, selection, savedProfile)
            if not recipe then return nil, reason end
            return checked, nil
        end,
        CharacterCreationProfileStore,
        function(player: Player)
            destroyPreviousCharacter(player)
        end,
        GameOptions.StartPlotSettings(),
        function(): string?
            local _, assetId, archetype = SpawnAssets.Select("")
            return if assetId and (archetype == "human_male" or archetype == "human_female") then archetype else nil
        end
    )
    CharacterCreationStreamingService.Start(creationSettings)
    creation:Bind(remotes)
    if creationSettings.enabled == true then
        preview:Bind(remotes)
        AssetWarmService.Bind(remotes, SpawnAssets.GetComponent)
        task.spawn(function()
            for _, id in ipairs({"human_male", "human_female"}) do
                local ready, failure = preview:Prepare(id, nil)
                if not ready then warn("[game1][character-creation] " .. id .. " preview: " .. tostring(failure)) end
            end
        end)
    end
    local function join(player: Player)
        -- Capture before Roblox clears Player.Character on disconnect. Keep this
        -- in memory; the final checkpoint below owns the DataStore write.
        player.CharacterRemoving:Connect(function(character)
            if CharacterCreationProfileStore.Get(player) and player:GetAttribute("CharacterCreationStatus") == "world" then
                CharacterCreationProfileStore.CapturePosition(player, character)
            end
        end)
        creation:Join(player)
    end
    local function flush(player: Player)
        if CharacterCreationProfileStore.Get(player) then
            local character = if player:GetAttribute("CharacterCreationStatus") == "world" then player.Character else nil
            if not CharacterCreationProfileStore.Flush(player, character, 10) then
                warn("[game1][character-profiles] final checkpoint unavailable for " .. tostring(player.UserId))
            end
        end
    end
    Players.PlayerAdded:Connect(join)
    Players.PlayerRemoving:Connect(function(player)
        flush(player)
        creation:Leave(player)
        CharacterCreationProfileStore.ForgetSession(player)
        spawning[player] = nil
        deathContexts[player] = nil
        creationSelections[player] = nil
    end)
    for _, player in Players:GetPlayers() do join(player) end
    local shuttingDown = false
    -- Low-frequency, staggered full-profile checkpoints also cover abnormal
    -- server termination. Studio intentionally never writes live DataStore.
    if not RunService:IsStudio() then
        task.spawn(function()
            while not shuttingDown do
                task.wait(45)
                for _, player in ipairs(Players:GetPlayers()) do
                    if shuttingDown then break end
                    if player:GetAttribute("CharacterCreationStatus") == "world"
                        and CharacterCreationProfileStore.Ready(player) then
                        task.spawn(CharacterCreationProfileStore.RememberPosition, player, player.Character)
                    end
                    task.wait(0.25)
                end
            end
        end)
    end
    game:BindToClose(function()
        shuttingDown = true
        local pending = 0
        for _, player in ipairs(Players:GetPlayers()) do
            pending += 1
            task.spawn(function()
                flush(player)
                pending -= 1
            end)
        end
        local deadline = os.clock() + 25
        while pending > 0 and os.clock() < deadline do task.wait(0.1) end
    end)
end

return table.freeze(CharacterService)
