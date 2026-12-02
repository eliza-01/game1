-- Shared server pose demand, independent of each client's visual stage.
-- Existing AI scheduler owns observation/admission. No additional timer.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local GameOptions = require(Shared:WaitForChild("GameOptions"))
local World = Shared:WaitForChild("world")
local Identity = require(Shared:WaitForChild("world"):WaitForChild("MnpcVisualIdentity"))
local Policy = require(World:WaitForChild("MnpcLodPolicy"))
local Registry = require(World:WaitForChild("MnpcLodRegistry"))
local Attack = require(Shared:WaitForChild("combat"):WaitForChild("AttackConfig"))
local DebugAccess = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local PlayerIndex = require(script.Parent:WaitForChild("PlayerSpatialIndex"))
local Root = require(script.Parent:WaitForChild("ActorTargetRoot"))
local PhysicalSleep = require(script.Parent:WaitForChild("ActorPhysicalSleep"))
local Demand = {}
local records, pending = {}, {}
local activeBuild = nil
local qualified = setmetatable({}, {__mode = "k"})
local HOLD, RETRY, READY_TIMEOUT = 5, 5, 15

local function enabled()
    -- Persisted Options is the sole authority; no per-Place override.
    return GameOptions.MnpcDemandEnabled()
end

local function profileOf(model)
    local key = Policy.Key(Identity.Kind(model), Identity.Slug(model))
    local entry = key and Registry.actors[key]
    return key and (entry and entry.profile or Registry.defaults), key
end

local function pinned(agent)
    local model = agent.model
    local nav = agent.recoveryNavigation
    return (nav and (nav.plan or nav.climb or nav.blockedPursuit or nav.mode == "Retry" or nav.mode == "BlockedWait"))
        or agent.state ~= "Idle" or agent.target ~= nil or agent.attacking
        or agent.returning or agent.retaliating or agent.specialCast or agent.homeRecall
        or agent.retreatPending or agent.attackPursuitActive or agent.returnAfterAttack
        or (agent.recovery and agent.recovery:Pending())
        or model:GetAttribute("MonsterSpawning") == true
        or model:GetAttribute("MonsterCombatActive") == true
        or model:GetAttribute("InCombat") == true
        or model:GetAttribute("ActiveSkillEffects") ~= nil
        or model:GetAttribute("Game1GameplayTestOwner") ~= nil
end

-- The spatial query is a conservative candidate envelope only. Each player
-- is tested against the same 3D LOD policy and their own current attack reach.
-- Aggro radius is not a visual radius: actual engagement is protected by pinned().
local function candidateRadius(model, profile)
    local collider = model:FindFirstChild("RootCollider")
    local extent = collider and collider.Size.Magnitude * 0.5 or 0
    return math.max(profile.full + profile.hysteresis,
        Policy.AttackReach(Attack.MaxAimDistance, extent, Attack.Range, Attack.MaxAimDistance)), extent
end

local function playerDemand(player, position, profile, previous, extent, margin)
    local character = player.Character
    local other = Root.Get(character)
    if not other then return nil end
    local distance = (other.Position - position).Magnitude
    local reach = Policy.AttackReach(character:GetAttribute("AttackRadius"), extent, Attack.Range, Attack.MaxAimDistance)
    if Policy.Resolve(math.max(0, distance - margin), previous, profile, distance <= reach + margin) == "FULL" then
        return distance
    end
    return nil
end

local function nearest(model, root, profile, full)
    local radius, extent = candidateRadius(model, profile)
    local previous = full and "FULL" or "LOD1"
    local result = math.huge
    for _, player in ipairs(PlayerIndex.Query(root.Position, radius)) do
        local distance = playerDemand(player, root.Position, profile, previous, extent, 0)
        if distance then result = math.min(result, distance) end
    end
    return result
end

-- Only a previously validated effective rig/loadout may skip initial FULL.
-- First instance of every type takes the original spawn/validation path.
function Demand.CanSpawnShell(model, root, template)
    if not enabled() then return false end
    local profile, key = profileOf(model)
    local keys = qualified[template]
    return Policy.Valid(profile) and profile.enabled and keys ~= nil and keys[key] == true
        and nearest(model, root, profile, true) == math.huge
end

-- DEV evidence at stable transitions only. No polling or extra network channel.
local function audit(model, stage)
    if not DebugAccess.ServerEnabled() then return end
    local meshes, bones, animators = 0, 0, 0
    for _, node in ipairs(model:GetDescendants()) do
        if node:IsA("MeshPart") then meshes = meshes + 1 end
        if node:IsA("Bone") then bones = bones + 1 end
        if node:IsA("Animator") then animators = animators + 1 end
    end
    model:SetAttribute("Game1MnpcResourceAudit", string.format("%s M%d B%d A%d H%d", stage,
        meshes, bones, animators, tonumber(model:GetAttribute("CombatHitboxCount")) or 0))
end

function Demand.Register(model, callbacks, initialShell, template)
    assert(records[model] == nil, "Duplicate MNPC demand owner")
    local stage = initialShell and "shell" or "full"
    records[model] = {callbacks = callbacks, stage = stage, retryAt = 0, template = template, model = model}
    model:SetAttribute("Game1MnpcDemandStage", stage)
    audit(model, stage)
end

function Demand.Remove(model)
    local record = records[model]
    if not record then return end
    PhysicalSleep.Wake(record, false)
    records[model], pending[record] = nil, nil
    if activeBuild == record and record.stage ~= "loading" then activeBuild = nil end
    -- Keep the single admission slot until any yielding preparation returns.
end

local function current(model, record)
    return records[model] == record and model.Parent ~= nil and model:GetAttribute("LifeState") == "Alive"
end

local function release(model, record)
    local ok, result = pcall(record.callbacks.release)
    if not ok then
        -- A failed release may be partial: never silently mark the actor FULL.
        record.stage = "fault"
        model:SetAttribute("Damageable", false)
        model:SetAttribute("Game1MnpcDemandStage", "fault")
        warn("[game1][mnpc-demand] release failed: " .. tostring(result))
        return false
    end
    if result == false then
        if record.stage ~= "full" then
            record.stage = "fault"
            model:SetAttribute("Damageable", false)
            model:SetAttribute("Game1MnpcDemandStage", "fault")
        end
        return false
    end
    record.stage = "shell"
    record.farSince = nil
    model:SetAttribute("Game1MnpcDemandStage", "shell")
    audit(model, "shell")
    return true
end

local function need(agent, full)
    local profile = profileOf(agent.model)
    if not enabled() or not Policy.Valid(profile) or not profile.enabled then return true, 0 end
    local distance = nearest(agent.model, agent.root, profile, full)
    if pinned(agent) then return true, distance == math.huge and 0 or distance end
    return distance < math.huge, distance
end

-- Cadence owner may sleep idle AI, but shell admission must be woken by
-- the same conservative radius used by demand, including live weapon reach.
function Demand.WakeRadius(agent)
    local record = records[agent.model]
    if not record then return nil, false end
    if record.stage == "preparing" or record.stage == "loading" then return nil, true end
    if record.stage ~= "shell" or not enabled() then return nil, false end
    local profile = profileOf(agent.model)
    if not Policy.Valid(profile) or not profile.enabled then return nil, true end
    local radius, extent = candidateRadius(agent.model, profile)
    -- The outer envelope includes maximum aim reach, but only a player whose
    -- real weapon reach / FULL threshold qualifies actually wakes this shell.
    local sleepRadius = record.motion and record.sleepRadius or 0
    return math.max(radius, sleepRadius), false, function(player, margin)
        if sleepRadius > 0 then
            local other = Root.Get(player.Character)
            if other then
                local delta = other.Position - agent.root.Position
                if delta.X * delta.X + delta.Z * delta.Z <= (sleepRadius + margin)^2 then return true end
            end
        end
        return playerDemand(player, agent.root.Position, profile, "LOD1", extent, margin) ~= nil
    end, math.max(profile.full + profile.hysteresis, extent + 8, sleepRadius)
end

function Demand.WakePhysical(model)
    local record = records[model]
    if record then PhysicalSleep.Wake(record, true) end
end

function Demand.PlayerWakeReach(player)
    local character = player.Character
    if not character then return 0 end
    return Policy.AttackReach(character:GetAttribute("AttackRadius"), 0, Attack.Range, Attack.MaxAimDistance)
end

function Demand.Step(agent, now, adaptive)
    local model = agent.model
    local record = records[model]
    if not record or not current(model, record) or record.stage == "fault" then return end
    if record.stage == "loading" then return end
    if record.stage == "preparing" then
        local ok, ready = pcall(record.callbacks.ready)
        if ok and ready then
            record.stage = "full"
            model:SetAttribute("Damageable", true)
            model:SetAttribute("Game1MnpcDemandStage", "full")
            audit(model, "full")
            if activeBuild == record then activeBuild = nil end
        elseif now >= record.readyUntil then
            if release(model, record) then record.retryAt = now + RETRY end
            if activeBuild == record then activeBuild = nil end
        end
        return
    end
    -- Disabled ordinary FULL path incurs no additional spatial query.
    if not enabled() and record.stage == "full" then record.farSince = nil; return end
    local wanted, distance = need(agent, record.stage == "full")
    -- Physical sleep is stricter than rig release: retain movement throughout
    -- the visible LOD1 ring, and wake early before any player reaches it.
    if record.stage == "shell" and record.callbacks.pauseWander then
        local profile = profileOf(model)
        local valid = adaptive and enabled() and Policy.Valid(profile) and profile.enabled
        local radius = valid and profile.hide + profile.hysteresis + 12 or 0
        if valid and model:GetAttribute("MonsterAggressive") == true and agent.aggroRadiusOf then
            radius = math.max(radius, agent.aggroRadiusOf(agent) + 12)
        end
        local mustWake = not valid or wanted or pinned(agent)
            or (record.motion and not agent.root.Anchored)
            or PlayerIndex.HasNearby(agent.root.Position, radius)
        if mustWake then
            PhysicalSleep.Wake(record, true)
        elseif not record.motion then
            record.sleepRadius = radius
            PhysicalSleep.Try(record, agent)
        end
    end
    if record.stage == "full" then
        if wanted or not record.callbacks.canRelease() then record.farSince = nil; return end
        -- Qualification is established only after native readiness and the
        -- original successful FULL path, and is scoped to this template/type.
        local _, key = profileOf(model)
        if record.template and key then
            local keys = qualified[record.template] or {}
            keys[key] = true
            qualified[record.template] = keys
        end
        record.farSince = record.farSince or now
        if now - record.farSince >= HOLD then release(model, record) end
    elseif record.stage == "shell" then
        if wanted and now >= record.retryAt then
            pending[record] = {agent = agent, distance = distance}
        else
            pending[record] = nil
        end
    end
end

-- One nearest-first admission after the existing AI batch, not whichever
-- actor happens to have the earliest AI deadline. Revalidate pending requests.
function Demand.Pump()
    if activeBuild then return end
    local best, bestDistance = nil, math.huge
    for record, request in pairs(pending) do
        local model = record.model
        if not current(model, record) or record.stage ~= "shell" then
            pending[record] = nil
        else
            local wanted, distance = need(request.agent, false)
            if not wanted then pending[record] = nil
            elseif not best or distance < bestDistance then
                best, bestDistance = record, distance
            end
        end
    end
    if not best then return end
    local record, model = best, best.model
    pending[record] = nil
    activeBuild = record
    record.stage = "loading"
    model:SetAttribute("Game1MnpcDemandStage", "loading")
    task.spawn(function()
        local function alive() return current(model, record) end
        local ok, result, assetError = pcall(record.callbacks.acquire, alive)
        if alive() then
            if ok and result == true then
                record.stage = "preparing"
                model:SetAttribute("Game1MnpcDemandStage", "preparing")
                record.readyUntil = os.clock() + READY_TIMEOUT
                return
            end
            warn("[game1][mnpc-demand] acquire failed: " .. tostring(result))
            if release(model, record) then
                if ok and assetError then
                    record.stage = "fault"
                    model:SetAttribute("Game1MnpcDemandStage", "fault")
                    model:SetAttribute("CombatHitboxError", assetError)
                    warn("[game1][mnpc-demand] permanent hitbox authoring error: " .. assetError)
                else
                    record.retryAt = os.clock() + RETRY
                end
            end
        end
        if activeBuild == record then activeBuild = nil end
    end)
end

return table.freeze(Demand)
