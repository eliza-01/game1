local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local VisualResolver = require(script.Parent:WaitForChild("MonsterVisualResolver"))
local CombatRoot = script.Parent.Parent:WaitForChild("combat")
local EntityHitboxService = require(CombatRoot:WaitForChild("EntityHitboxService"))
local DeathLifecycleService = require(CombatRoot:WaitForChild("DeathLifecycleService"))

local MnpcLifecycle = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcEntityLifecycle"))
local Demand = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcDemandLifecycle"))
local MonsterAgentLifecycle = require(script.Parent:WaitForChild("MonsterAgentLifecycle"))
local NpcEquipment = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcEquipmentService"))
local NpcRigBinding = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcAnimationRigBinding"))
local MonsterRigBuilder = require(script.Parent:WaitForChild("MonsterRigBuilder"))
local TintRuntime = require(script.Parent:WaitForChild("MonsterTintRuntime"))
local MonsterSpawnGeometry = require(script.Parent:WaitForChild("MonsterSpawnGeometry"))
local MonsterAnimationTrackFactory = require(script.Parent:WaitForChild("MonsterAnimationTrackFactory"))
local MonsterInitialAttributes = require(script.Parent:WaitForChild("MonsterInitialAttributes"))
local MonsterAttackOrigin = require(script.Parent:WaitForChild("MonsterAttackOrigin"))
local MonsterWanderController = require(script.Parent:WaitForChild("MonsterWanderController"))
local MonsterDeathLifecycle = require(script.Parent:WaitForChild("MonsterDeathLifecycle"))
local MonsterIdlePresentation = require(script.Parent:WaitForChild("MonsterIdlePresentation"))
local MonsterPopulationController = require(script.Parent:WaitForChild("MonsterPopulationController"))
local MonsterSpawnPresentation = require(script.Parent:WaitForChild("MonsterSpawnPresentation"))
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local TestAppearance = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestAppearance"))
-- Audio is optional: never make monster population depend on sound startup.
local soundOk, MonsterSoundEvents = pcall(function()
    return require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("MonsterSoundEvents"))
end)
if not soundOk then
    warn("[game1][sounds] gameplay audio disabled: " .. tostring(MonsterSoundEvents))
    MonsterSoundEvents = { Has = function() return false end, Emit = function() end }
end
local MonsterSpawnerService = {}
local started = false
local spawnRandom = Random.new()
local monstersFolder: Folder? = nil

local function ensureMonstersFolder(): Folder
    local existing = Workspace:FindFirstChild("Monsters")
    if existing and not existing:IsA("Folder") then
        error("Workspace.Monsters exists but is not a Folder")
    end
    if not existing then
        existing = Instance.new("Folder")
        existing.Name = "Monsters"
        existing.Parent = Workspace
    end
    monstersFolder = existing :: Folder
    return monstersFolder
end

local spawnGeometry = MonsterSpawnGeometry.new(spawnRandom, ensureMonstersFolder)

-- The same RNG is shared with spawn geometry and wander. Presentation consumes it
-- only on idle loop events, preserving M90/M91 random-draw ordering.
local population: any -- Initialized after spawnOne; release callbacks share the same population.
local idlePresentation = MonsterIdlePresentation.new(spawnRandom)
local wanderController = MonsterWanderController.new(spawnRandom, spawnGeometry, idlePresentation)

local function releaseInstance(state: any, model: Model, scheduleRespawn: boolean, externallyDestroying: boolean?)
    local entry = state.instances[model]
    if entry == nil then
        return
    end
    Demand.Remove(model)
    population:UnregisterInstance(state, model)
    DeathLifecycleService.Cancel(model)
    if entry.spawnPresentation then
        entry.spawnPresentation:Cancel()
    end
    wanderController:Dispose(entry)
    for _, connection in ipairs(entry.connections or {}) do
        connection:Disconnect()
    end
    table.clear(entry.connections or {})
    for _, connection in ipairs(entry.idleConnections or {}) do connection:Disconnect() end
    table.clear(entry.idleConnections or {})
    idlePresentation.stopIdleState(entry)
    idlePresentation.stopTrack(entry.combatIdleTrack)
    idlePresentation.stopTrack(entry.deathTrack)
    if externallyDestroying then
        -- Deferred Destroying signals can run after the instance is locked.
        -- Detach removes its hitbox binding first; remaining attribute writes are best effort.
        pcall(EntityHitboxService.Detach, model)
    else
        MonsterAgentLifecycle.Unbind(model)
        EntityHitboxService.Detach(model)
        if entry.rigLease then entry.rigLease:Release() end
    end
    if model.Parent and not externallyDestroying then
        model:Destroy()
    end
    if scheduleRespawn then
        population:ScheduleRespawn(state, entry.diedAt)
    end
end

local deathLifecycle = MonsterDeathLifecycle.new({
    stopWanderMovement = function(entry: any) wanderController:Stop(entry) end,
    stopIdleState = idlePresentation.stopIdleState,
    stopTrack = idlePresentation.stopTrack,
    releaseInstance = releaseInstance,
})

local function watch(entry: any, signal: RBXScriptSignal, callback: (...any) -> ())
    local connection = signal:Connect(callback)
    table.insert(entry.connections, connection)
end

local function bindIdleGeneration(state, model, entry)
    local connections = {}
    entry.idleConnections = connections
    idlePresentation.BindIdleEvents(model, entry, function(signal, callback)
        table.insert(connections, signal:Connect(callback))
    end, function()
        return state.instances[model] == entry and entry.idleConnections == connections
    end)
end

local function releaseLivePose(model, entry)
    model:SetAttribute("Damageable", false)
    model:SetAttribute("Game1MnpcRigReady", false)
    MonsterAgentLifecycle.DetachPose(model)
    for _, connection in ipairs(entry.idleConnections or {}) do connection:Disconnect() end
    entry.idleConnections = nil
    local tracks = {}
    for _, choice in ipairs(entry.idleChoices or {}) do tracks[choice.track] = true end
    for _, field in ipairs({"idleTrack", "combatIdleTrack", "walkTrack", "runTrack", "deathTrack"}) do
        local track = entry[field]
        if track then tracks[track] = true end
        entry[field] = nil
    end
    for track in pairs(tracks) do track:Destroy() end
    entry.idleChoices = {}
    entry.activeIdleSpecial = nil
    EntityHitboxService.Detach(model)
    if entry.rigLease then entry.rigLease:Release() end
    entry.rigLease = nil
    entry.visual = nil
    entry.spawnPresentation = nil -- completed reveal owns references to the old rig
    return true
end

local function prepareVisual(model, visual, lease, resolved)
    if resolved.kind == "NPC" then
        local set = NpcEquipment.Equip(model, resolved.definition.slug, resolved.equipment, lease)
        if set ~= resolved.equipment.weaponSet then return false end
        return NpcRigBinding.Align(visual, resolved.definition.slug, resolved.profile, set)
    end
    model:SetAttribute("RuntimeAnimationRootBridgeCount", MonsterRigBuilder.Prepare(visual, resolved.definition))
    return true
end

local function spawnOne(state: any): Model?
    local record = state.record
    local resolved = VisualResolver.Resolve(record)
    if not resolved then
        warn("[game1][monster-spawn] no usable model/stub for " .. tostring(record.balanceId or record.monsterSlug))
        return nil
    end
    local definition, template, profile = resolved.definition, resolved.template, resolved.profile
    local slug = definition.slug

    local instanceId = tostring(record.spawnId or "spawn") .. "-" .. tostring(math.floor(os.clock() * 1000)) .. "-" .. tostring(spawnRandom:NextInteger(1000, 9999))
    local surface = if record.testOwner then record.testSurface else spawnGeometry:RandomSpawnPoint(record)
    local yaw = if record.testOwner then math.rad(record.testYaw) else spawnRandom:NextNumber(0, math.pi * 2)
    local model, navigationRoot, humanoid = MnpcLifecycle.Create(slug .. "_" .. instanceId:sub(-4), surface, yaw, "Monster")
    MnpcLifecycle.CopyTemplateMetadata(model, template)
    if record.testOwner then state.testConstructing = model end
    -- NPC template metadata must never reclassify this gameplay monster.
    model:SetAttribute("NpcSlug", nil)
    model:SetAttribute("Game1NpcRuntime", nil)
    local applied, attributeError = pcall(MonsterInitialAttributes.Apply, model, definition, record, instanceId)
    if not applied then
        -- No publication, rig lease or population slot yet. Do not retain a
        -- partially initialized shell if an authored rarity is invalid.
        model:Destroy()
        if record.testOwner then state.testConstructing = nil end
        error(attributeError, 0)
    end
    MonsterAttackOrigin.Apply(model, resolved)
    model:SetAttribute("Game1MnpcVisualKind", resolved.kind)
    model:SetAttribute("Game1MnpcVisualSlug", slug)
    model:SetAttribute("Game1MnpcVisualWeaponSet", resolved.equipment and resolved.equipment.weaponSet or nil)
    model:SetAttribute("Game1MonsterVisualStub", resolved.stub == true)
    model:SetAttribute("Game1MnpcFullModelId", tostring(definition.modelAssetId or ""))
    model:SetAttribute("Damageable", false)
    local prepared = MnpcLifecycle.PrepareShell(model, navigationRoot, template, surface, yaw, "Monster")
    local riseFromGround = not record.testOwner and not resolved.stub and definition.behavior and definition.behavior.riseFromGround == true
    local initialShell = prepared ~= nil and not record.testOwner and not riseFromGround
        and Demand.CanSpawnShell(model, navigationRoot, template)
    local visual, rigLease
    if not initialShell then
        visual, rigLease = MnpcLifecycle.AttachRig(model, navigationRoot, template, surface, yaw, "Monster", prepared)
        if not visual then
            model:Destroy()
            warn("[game1][monster-spawn] monster contains no usable visual rig: " .. slug)
            return nil
        end
        if not prepareVisual(model, visual, rigLease, resolved) then
            rigLease:Release()
            model:Destroy()
            return nil
        end
    end
    -- The GP inspection mode keeps its existing per-player persistent proxy.
    local persistentOwner = if RunService:IsStudio() and Workspace.StreamingEnabled
        and record.testOwner and record.testZone and record.testZone <= 6
        then Players:GetPlayerByUserId(record.testOwner) else nil
    if persistentOwner then model.ModelStreamingMode = Enum.ModelStreamingMode.PersistentPerPlayer end
    -- A previously qualified distant shell does not need a visual spawn reveal.
    -- Rise-from-ground and gameplay-test actors keep the original spawn path.
    model:SetAttribute("MonsterSpawning", not initialShell)
    model:SetAttribute("MonsterHomePosition", navigationRoot.Position)
    MnpcLifecycle.Publish(model, navigationRoot, ensureMonstersFolder())
    if persistentOwner then model:AddPersistentPlayer(persistentOwner) end
    if record.testOwner then
        local row = assert(Balance.Monster(record.testBalanceId))
        local color = Balance.Grade.Color(row.level)
        TestAppearance.Tint(visual, color)
        local title = if row.nameEn and row.nameEn ~= "" then row.nameEn else "Monster_" .. row.id:sub(-3)
        if row.skills then
            local names = {}
            for _, a in ipairs(row.skills) do table.insert(names, Balance.Skill(a.skillId).name) end
            title = table.concat(names, " + ")
        end
        local proxy = row.nameEn ~= "Gremlin" or row.skills ~= nil
        if record.testKind ~= "group" and (not record.testZone or record.testZone > 6) then
            TestAppearance.Label(model, ("%s · %s · LVL %d\n%d HP · %d ATK"):format(title .. (if proxy then " [proxy]" else ""), model:GetAttribute("MonsterCombatType"), row.level, row.hp, row.damage), color)
        end
        model:SetAttribute("MonsterDisplayName", title)
        model:SetAttribute("GameplayTestVisualPlaceholder", proxy)
    end
    local spawnPresentation, hitbox
    local entry = {idleChoices = {}}
    if not initialShell then
        spawnPresentation = MonsterSpawnPresentation.Prepare(model, visual, navigationRoot, humanoid, riseFromGround)
        hitbox = EntityHitboxService.Attach(model, visual)
        if hitbox.count <= 0 then
            EntityHitboxService.Detach(model)
            if rigLease then rigLease:Release() end
            model:Destroy()
            return nil
        end
        entry = MonsterAnimationTrackFactory.Load(
            profile, model, visual
        )
    end
    entry.visual = visual
    entry.rigLease = rigLease
    entry.navigationRoot = navigationRoot
    entry.humanoid = humanoid
    entry.wandering = false
    entry.dying = false
    entry.deathPoseHeld = false
    entry.connections = {}
    entry.spawnPresentation = spawnPresentation
    population:RegisterInstance(state, model, entry)
    if not record.testOwner and not resolved.stub and resolved.kind == "Monster" then
        TintRuntime.Register(model, visual, definition, template)
    elseif not record.testOwner and model:GetAttribute("MonsterRarity") ~= "origin" then
        model:SetAttribute("MonsterTintState", "FALLBACK")
        model:SetAttribute("MonsterTintError", "Direct monster template unavailable")
    end
    MonsterSoundEvents.Emit(model, "spawn")
    if MonsterSoundEvents.Has(model, "land") then
        watch(entry, humanoid.StateChanged, function(_, newState)
            if newState == Enum.HumanoidStateType.Landed and model:GetAttribute("LifeState") == "Alive"
                and model:GetAttribute("MonsterSpawning") ~= true then MonsterSoundEvents.Emit(model, "land") end
        end)
    end

    if spawnPresentation then
        bindIdleGeneration(state, model, entry)
        idlePresentation.playBaseIdle(model, entry)
        spawnPresentation:Start(function()
            if state.instances[model] == entry and not entry.dying then
                if not record.testOwner then wanderController:Start(state, model, entry) end
            end
        end)
    else
        wanderController:Start(state, model, entry)
    end

    watch(entry, model:GetAttributeChangedSignal("MonsterCombatActive"), function()
        if state.instances[model] ~= entry or entry.dying then
            return
        end
        if model:GetAttribute("MonsterCombatActive") == true then
            MonsterSoundEvents.Emit(model, "aggro")
            wanderController:Stop(entry, true)
            model:SetAttribute("MonsterWanderRouteLength", 0)
            idlePresentation.stopIdleState(entry)
            idlePresentation.stopTrack(entry.combatIdleTrack)
            model:SetAttribute("MonsterIdleVariant", nil)
        else
            wanderController:Stop(entry)
            model:SetAttribute("MonsterWanderRouteLength", 0)
            if model:GetAttribute("InCombat") == true then
                idlePresentation.playCombatIdleState(model, entry)
            else
                idlePresentation.playBaseIdle(model, entry)
            end
        end
    end)

    watch(entry, model:GetAttributeChangedSignal("InCombat"), function()
        if state.instances[model] ~= entry or entry.dying or model:GetAttribute("MonsterCombatActive") == true then
            return
        end
        wanderController:Stop(entry)
        model:SetAttribute("MonsterWanderRouteLength", 0)
        if model:GetAttribute("InCombat") == true then
            idlePresentation.playCombatIdleState(model, entry)
        else
            idlePresentation.stopTrack(entry.combatIdleTrack)
            idlePresentation.playBaseIdle(model, entry)
        end
    end)

    watch(entry, model:GetAttributeChangedSignal("RunSpeed"), function()
        if state.instances[model] == entry then
            wanderController:Refresh(model, entry)
        end
    end)
    watch(entry, model:GetAttributeChangedSignal("MonsterLocomotionMode"), function()
        if state.instances[model] == entry then
            wanderController:Refresh(model, entry)
        end
    end)
    watch(entry, model:GetAttributeChangedSignal("LifeState"), function()
        if state.instances[model] ~= entry then
            return
        end
        if tostring(model:GetAttribute("LifeState") or "") == "Dying" then
            entry.diedAt = os.clock()
            if entry.spawnPresentation then entry.spawnPresentation:Cancel() end
            Demand.Remove(model)
            if entry.visual and entry.deathTrack then
                deathLifecycle:Begin(state, model, entry)
            elseif model:GetAttribute("Game1MnpcDemandStage") ~= nil then
                -- An externally forced death of a sleeping shell cannot play a
                -- corpse animation. Retire the occupied population slot once.
                releaseInstance(state, model, true)
            else
                deathLifecycle:Begin(state, model, entry)
            end
        end
    end)
    watch(entry, model.Destroying, function()
        -- External Model:Destroy must release connections, tracks and hitbox too.
        if state.instances[model] == entry then
            releaseInstance(state, model, false, true)
        end
    end)
    if not initialShell then MnpcLifecycle.MarkRigReady(model) end
    if prepared and not record.testOwner and (initialShell or (hitbox and hitbox.count > 0 and entry.deathTrack)) then
        Demand.Register(model, {
            pauseWander = function() return wanderController:Pause(entry) end,
            resumeWander = function()
                if state.instances[model] == entry and model.Parent and not entry.dying then
                    wanderController:Start(state, model, entry)
                end
            end,
            canRelease = function()
                return model:GetAttribute("Damageable") == true and MonsterAgentLifecycle.HasPose(model)
            end,
            release = function() return releaseLivePose(model, entry) end,
            acquire = function(alive)
                local nextVisual, nextLease = MnpcLifecycle.AttachRig(model, navigationRoot, template, surface, yaw, "Monster", prepared)
                if not nextVisual then return false end
                entry.visual, entry.rigLease = nextVisual, nextLease
                if not prepareVisual(model, nextVisual, nextLease, resolved) then return false end
                local nextHitbox = EntityHitboxService.Attach(model, nextVisual)
                if not alive() then pcall(EntityHitboxService.Detach, model); return false end
                if nextHitbox.count <= 0 then return false, nextHitbox.error end
                local nextTracks = MonsterAnimationTrackFactory.Load(
                    profile, model, nextVisual)
                if not alive() then
                    -- The rig owner may already have destroyed its Animator.
                    return false
                end
                for field, value in pairs(nextTracks) do entry[field] = value end
                if not entry.deathTrack then return false end
                bindIdleGeneration(state, model, entry)
                if entry.wandering then
                    wanderController:Refresh(model, entry)
                elseif model:GetAttribute("InCombat") == true then
                    idlePresentation.playCombatIdleState(model, entry)
                else
                    idlePresentation.playBaseIdle(model, entry)
                end
                TintRuntime.Attach(model, nextVisual)
                MnpcLifecycle.MarkRigReady(model)
                return true
            end,
            ready = function() return MonsterAgentLifecycle.HasPose(model) end,
        }, initialShell, template)
    end
    return model
end

-- Population owns spawn records, live slots, maxAlive and delayed respawns.
-- The callback is injected to keep instance construction and presentation in Spawner.
population = MonsterPopulationController.new(spawnOne)

function MonsterSpawnerService.TestTemplateSize(): Vector3?
    local visual = VisualResolver.Resolve({monsterSlug="gremlin"})
    local template = visual and visual.template
    return if template and template:IsA("Model") then template:GetExtentsSize() else nil
end
function MonsterSpawnerService.AddTest(record: any): any
    assert(started and record.testOwner and Balance.Monster(record.testBalanceId), "Invalid test spawn")
    return population:AddTest(record, function(state, model)
        if state.instances[model] then releaseInstance(state, model, false)
        elseif model.Parent then model:Destroy() end
    end)
end
function MonsterSpawnerService.FillTest(state: any): Model?
    return population:FillTest(state)
end
function MonsterSpawnerService.RemoveTest(state: any)
    population:RemoveTest(state)
end

function MonsterSpawnerService.Start()
    if started then
        return
    end
    started = true
    ensureMonstersFolder()

    -- Death runs as a normal one-shot. PreAnimation only catches the step that
    -- would reach/pass AnimationTrack.Length and freezes the already-evaluated
    -- visible pose. DeathIdle must never seek into a terminal reset sample.
    RunService.PreAnimation:Connect(function(deltaTimeSim)
        for _, state in pairs(population:States()) do
            for model, entry in pairs(state.instances) do
                deathLifecycle:Maintain(state, model, entry, deltaTimeSim)
            end
        end
    end)

    local count = population:Start()
    print(("[game1][monster-spawn] %d authored spawn(s) active"):format(count))
end

return table.freeze(MonsterSpawnerService)
