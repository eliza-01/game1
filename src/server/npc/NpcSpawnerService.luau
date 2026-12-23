-- NPC population/death/respawn owner. Combat decisions and navigation live in separate services.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local NpcShared = Shared:WaitForChild("npc")
local NpcRegistry = require(NpcShared:WaitForChild("NpcRegistry"))
local NpcAnimationRegistry = require(NpcShared:WaitForChild("NpcAnimationRegistry"))
local NpcSpawnRegistry = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local NpcDialogService = require(script.Parent:WaitForChild("NpcDialogService"))
local PlacedRole = require(script.Parent:WaitForChild("NpcPlacedRole"))
local ShopService = require(script.Parent:WaitForChild("ShopService"))
local BufferService = require(script.Parent:WaitForChild("NpcBufferService"))
local Capabilities = require(script.Parent:WaitForChild("NpcCapabilityRegistry"))
local CombatRoot = script.Parent.Parent:WaitForChild("combat")
local EntityHitboxService = require(CombatRoot:WaitForChild("EntityHitboxService"))
local DeathLifecycleService = require(CombatRoot:WaitForChild("DeathLifecycleService"))
local MnpcLifecycle = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcEntityLifecycle"))
local DeathPhysics = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorDeathPhysics"))
local Demand = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcDemandLifecycle"))
local NpcAnimationRigBinding = require(script.Parent:WaitForChild("NpcAnimationRigBinding"))
local NpcAnimationService = require(script.Parent:WaitForChild("NpcAnimationService"))
local NpcEquipmentService = require(script.Parent:WaitForChild("NpcEquipmentService"))
local NpcCombatAIService = require(script.Parent:WaitForChild("NpcCombatAIService"))

local NpcSpawnerService = {}
local started = false
local states: {[string]: any} = {}
local random = Random.new()

local function folder(): Folder
    local current = Workspace:FindFirstChild("NPCs")
    if current and not current:IsA("Folder") then
        error("Workspace.NPCs must be a Folder")
    end
    if not current then
        current = Instance.new("Folder")
        current.Name = "NPCs"
        current.Parent = Workspace
    end
    return current :: Folder
end

local function modelAtPath(path: string): Model?
    local parts = string.split(path, ".")
    if parts[1] ~= "ServerStorage" then
        return nil
    end
    local instance: Instance? = ServerStorage
    for index = 2, #parts do
        instance = if instance then instance:FindFirstChild(parts[index]) else nil
        if not instance then
            return nil
        end
    end
    return if instance and instance:IsA("Model") then instance else nil
end

local function finite(value: any, fallback: number): number
    local n = tonumber(value)
    return if n and n == n and n > -math.huge and n < math.huge then n else fallback
end

local function spawnPosition(record: any): Vector3
    -- NPCs occupy the exact authored point, including underground rooms.
    local point = record.position or {}
    return Vector3.new(finite(point.x, 0), finite(point.y, 0), finite(point.z, 0))
end

local function release(state: any, entity: Model, scheduleRespawn: boolean, externallyDestroying: boolean?)
    local entry = state.instances[entity]
    if not entry then
        return
    end
    Demand.Remove(entity)
    state.instances[entity] = nil
    DeathLifecycleService.Cancel(entity)
    NpcCombatAIService.Unbind(entity)
    if entry.presentation then
        entry.presentation.Destroy()
    end
    if externallyDestroying then
        pcall(EntityHitboxService.Detach, entity)
    else
        EntityHitboxService.Detach(entity)
        if entry.rigLease then entry.rigLease:Release() end
        if entity.Parent then entity:Destroy() end
    end
    if scheduleRespawn then
        task.delay(math.max(0, finite(state.record.respawnSeconds, 10)), function()
            if state.active then
                state.fill()
            end
        end)
    end
end

-- Resolve once per spawn, never in the AI/presentation loop. The visual asset
-- still owns rig, equipment, animation, sound and LOD identity.
local function resolveIdentity(record, asset)
    local id = record.npcDefinitionId
    local stats = table.clone(asset.stats or {})
    local behavior = table.clone(asset.behavior or {})
    if id == nil then
        -- A pre-M803 saved Place is safe until the authoring manifest exports.
        return {}, stats, behavior
    end
    local identity = (NpcSpawnRegistry.definitions or {})[id]
    if not identity or identity.assetSlug ~= record.monsterSlug then
        return nil
    end
    if identity.profileId ~= "asset_default" then
        local profile = (NpcSpawnRegistry.profiles or {})[identity.profileId]
        if not profile then return nil end
        stats = table.clone(profile.stats or {})
        behavior = table.clone(profile.behavior or {})
    end
    for key, value in pairs(identity.stats or {}) do stats[key] = value end
    for key, value in pairs(identity.behavior or {}) do behavior[key] = value end
    return identity, stats, behavior
end

local function spawnOne(state: any): boolean
    local record = state.record
    local slug = tostring(record.monsterSlug or "") -- internal spawn serialization is shared with monsters
    local definition = (NpcRegistry.npcs or {})[slug]
    if not definition or definition.status ~= "PUBLISHED" then
        warn("[game1][npc] NPC is missing or unpublished: " .. slug)
        return false
    end
    local identity, stats, behavior = resolveIdentity(record, definition)
    if not identity then
        warn("[game1][npc] missing/mismatched definition or profile: " .. tostring(record.npcDefinitionId))
        return false
    end
    local template = modelAtPath(tostring(definition.serverStoragePath or ""))
    if not template then
        warn("[game1][npc] NPC template is not synced to ServerStorage: " .. slug)
        return false
    end
    local surface = spawnPosition(record)
    local yaw = math.rad(finite(record.yawDegrees, 0))
    local entity, root = MnpcLifecycle.Create(slug .. "_" .. tostring(random:NextInteger(100000, 999999)), surface, yaw, "NPC")
    MnpcLifecycle.CopyTemplateMetadata(entity, template)
    entity:SetAttribute("Damageable", false)
    local prepared = MnpcLifecycle.PrepareShell(entity, root, template, surface, yaw, "NPC")
    local equipmentContext = NpcEquipmentService.Resolve(slug)
    entity:SetAttribute("NpcWeaponType", equipmentContext.weaponType)
    entity:SetAttribute("NpcWeaponSet", equipmentContext.weaponSet)
    entity:SetAttribute("Game1NpcRuntime", true)
    entity:SetAttribute("NpcSlug", slug)
    entity:SetAttribute("NpcDefinitionId", identity.id)
    entity:SetAttribute("NpcProfileId", identity.profileId)
    entity:SetAttribute("SpawnId", tostring(record.spawnId or ""))
    NpcDialogService.Bind(entity, root, identity.id, record)
    entity:SetAttribute("Game1MnpcFullModelId", tostring(definition.modelAssetId or ""))
    -- Same authored attack range used by NpcCombatAIService.Bind.
    entity:SetAttribute("NpcAttackRadius", math.max(0, finite(behavior.attackRadiusStuds, 3)))
    entity:SetAttribute("NpcRetaliateWhenAttacked", behavior.retaliateWhenAttacked == true)
    local initialShell = prepared ~= nil and Demand.CanSpawnShell(entity, root, template)
    local visual, rigLease
    if not initialShell then
        visual, rigLease = MnpcLifecycle.AttachRig(entity, root, template, surface, yaw, "NPC", prepared)
        if not visual then
            entity:Destroy()
            warn("[game1][npc] published model has no usable visual rig: " .. slug)
            return false
        end
    end
    MnpcLifecycle.Publish(entity, root, folder())
    local hp = math.max(1, finite(stats.MaxHP, 100))
    local profile = (NpcAnimationRegistry.profiles or {})[slug]
    local weaponSet, aligned = equipmentContext.weaponSet, false
    if not initialShell then
        weaponSet = NpcEquipmentService.Equip(entity, slug, equipmentContext, rigLease)
        aligned = NpcAnimationRigBinding.Align(visual, slug, profile, weaponSet)
    end
    entity:SetAttribute("NpcHomeRadiusStuds", math.clamp(finite(record.homeRadiusStuds, 16), 1, 10000))
    entity:SetAttribute("LifeState", "Alive")
    entity:SetAttribute("InCombat", false)
    entity:SetAttribute("CombatState", "Peace")
    entity:SetAttribute("CombatUntilServerTime", 0)
    entity:SetAttribute("HP", hp)
    entity:SetAttribute("MaxHP", hp)
    entity:SetAttribute("Damage", math.max(0, finite(stats.Damage, 10)))
    entity:SetAttribute("Defense", math.max(0, finite(stats.Defense, 0)))
    entity:SetAttribute("CritChance", math.clamp(finite(stats.CritChance, 0), 0, 100))
    entity:SetAttribute("AttackSpeed", math.max(1, finite(stats.AttackSpeed, 100)))
    entity:SetAttribute("RunSpeed", math.max(0, finite(stats.RunSpeed, 50)))
    local hitbox
    if not initialShell then
        hitbox = EntityHitboxService.Attach(entity, visual)
        if hitbox.count <= 0 then
            EntityHitboxService.Detach(entity)
            if rigLease then rigLease:Release() end
            entity:Destroy()
            return false
        end
    end
    local entry = { root = root, visual = visual, rigLease = rigLease, equipmentContext = equipmentContext, presentation = nil, dying = false }
    state.instances[entity] = entry
    local poseTicket = NpcCombatAIService.Bind(entity, root, function()
        -- Do not use the death/respawn delay for a leash violation. Release
        -- every rig/hitbox/animation resource and refill the one occupied slot.
        if state.instances[entity] ~= entry then return end
        release(state, entity, false)
        task.defer(function()
            if state.active then state.fill() end
        end)
    end)
    entity:GetAttributeChangedSignal("LifeState"):Connect(function()
        if state.instances[entity] ~= entry then
            return
        end
        if entity:GetAttribute("LifeState") == "Dying" and not entry.dying then
            entry.dying = true
            Demand.Remove(entity)
            entity:SetAttribute("Damageable", false)
            NpcCombatAIService.Unbind(entity)
            EntityHitboxService.Detach(entity)
            DeathPhysics.Lock(entity, entry.root)
            if entry.presentation then
                entry.presentation.BeginDeath()
            else
                release(state, entity, true)
            end
        end
    end)
    entity.Destroying:Connect(function()
        -- External removals still schedule a single replacement at the same point.
        if state.instances[entity] == entry then
            release(state, entity, true, true)
        end
    end)
    if not poseTicket then
        release(state, entity, false)
        return false
    end
    if initialShell then
        -- Bind registers AI and reserves a pose ticket. A dormant entity must
        -- relinquish that ticket before the common acquire path can use it.
        NpcCombatAIService.DetachPresentation(entity)
    else
        local ok, presentation = pcall(NpcAnimationService.Create, entity, visual, profile)
        if not ok then
            warn("[game1][npc] pose preparation failed: " .. tostring(presentation))
            release(state, entity, false)
            return false
        end
        if state.instances[entity] ~= entry or not NpcCombatAIService.AttachPresentation(entity, poseTicket, presentation) then
            presentation.Destroy()
            release(state, entity, false)
            return false
        end
        entry.presentation = presentation
        MnpcLifecycle.MarkRigReady(entity)
        entity:SetAttribute("Damageable", true)
    end
    -- Only stable effective loadouts qualify for the reversible lifecycle.
    if prepared and (initialShell or (aligned and hitbox and hitbox.count > 0 and weaponSet == equipmentContext.weaponSet
        and entity:GetAttribute("NpcWeaponType") == equipmentContext.weaponType)) then
        Demand.Register(entity, {
            canRelease = function() return entry.presentation ~= nil and entity:GetAttribute("Damageable") == true end,
            release = function()
                entity:SetAttribute("Damageable", false)
                entity:SetAttribute("Game1MnpcRigReady", false)
                NpcCombatAIService.DetachPresentation(entity)
                if entry.presentation then entry.presentation.Destroy() end
                entry.presentation = nil
                EntityHitboxService.Detach(entity)
                if entry.rigLease then entry.rigLease:Release() end
                entry.rigLease = nil
                entry.visual = nil
                return true
            end,
            acquire = function(alive)
                local ticket = NpcCombatAIService.BeginPresentation(entity)
                if not ticket then return false end
                local nextVisual, nextLease = MnpcLifecycle.AttachRig(entity, root, template, surface, yaw, "NPC", prepared)
                if not nextVisual then return false end
                entry.visual, entry.rigLease = nextVisual, nextLease
                local mountedSet = NpcEquipmentService.Equip(entity, slug, equipmentContext, nextLease)
                if mountedSet ~= weaponSet or entity:GetAttribute("NpcWeaponType") ~= equipmentContext.weaponType then
                    entity:SetAttribute("NpcWeaponType", equipmentContext.weaponType)
                    entity:SetAttribute("NpcWeaponSet", weaponSet)
                    return false
                end
                if not NpcAnimationRigBinding.Align(nextVisual, slug, profile, mountedSet) then return false end
                local nextHitbox = EntityHitboxService.Attach(entity, nextVisual)
                if not alive() then pcall(EntityHitboxService.Detach, entity); return false end
                if nextHitbox.count <= 0 then return false, nextHitbox.error end
                local nextPresentation = NpcAnimationService.Create(entity, nextVisual, profile)
                if not alive() or not NpcCombatAIService.AttachPresentation(entity, ticket, nextPresentation) then
                    nextPresentation.Destroy()
                    return false
                end
                entry.presentation = nextPresentation
                MnpcLifecycle.MarkRigReady(entity)
                return true
            end,
            ready = function() return entry.presentation ~= nil end,
        }, initialShell, template)
    end
    return true
end

local function fill(state: any)
    if not state.active or state.filling then
        return
    end
    state.filling = true
    -- Exactly one living/dying NPC per authored spawn record. Legacy
    -- maxAlive/spawnRadius values from older manifests are ignored.
    if next(state.instances) == nil then
        spawnOne(state)
    end
    state.filling = false
end

function NpcSpawnerService.Start()
    if started then return end
    started = true
    ShopService.Start()
    BufferService.Start()
    Capabilities.Register("open_buffer", function(player,npc,action) BufferService.Open(player,npc,action.bufferId) end)
    NpcDialogService.Start()
    NpcCombatAIService.Start()
    folder()
    RunService.PreAnimation:Connect(function(delta)
        for _, state in pairs(states) do
            for entity, entry in pairs(state.instances) do
                if entry.presentation and entry.presentation.Step(delta) and entry.dying then
                    entity:SetAttribute("NpcAnimationState", "death_idle")
                    DeathLifecycleService.BeginDeathIdle(entity, entry.root, entry.visual, function()
                        release(state, entity, true)
                    end)
                end
            end
        end
    end)
    local count = 0
    for _, record in ipairs(NpcSpawnRegistry.records or {}) do
        if PlacedRole.IsActive(record) then
            local state = { record = record, active = true, filling = false, instances = {} }
            state.fill = function() fill(state) end
            states[tostring(record.spawnId or count + 1)] = state
            fill(state)
            count += 1
        end
    end
    print(("[game1][npc] %d spawn record(s) active"):format(count))
end

return table.freeze(NpcSpawnerService)
