-- Server-authoritative NPC combat: player aggro, pursuit and distance-based attacks.
-- Equipment and weapon volumes are presentation only; hit validation uses the
-- same range/line-of-sight + DamageService contract as monster attacks.
-- A single scheduler updates all agents, rather than one unbounded loop per NPC.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local NpcRegistry = require(Shared:WaitForChild("npc"):WaitForChild("NpcRegistry"))
local NpcAnimationRegistry = require(Shared:WaitForChild("npc"):WaitForChild("NpcAnimationRegistry"))
local AnimationSpeedScaling = require(Shared:WaitForChild("animation"):WaitForChild("AnimationSpeedScaling"))
local NpcMovementPolicy = require(Shared:WaitForChild("npc"):WaitForChild("NpcMovementPolicy"))
local AttackTimelineConfig = require(Shared:WaitForChild("combat"):WaitForChild("AttackTimelineConfig"))
local WeightedAnimationChoice = require(Shared:WaitForChild("animation"):WaitForChild("WeightedAnimationChoice"))
local DamageSignals = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("ActorDamageSignals"))
local CombatStateService = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("CombatStateService"))
local HostilePursuitRegistry = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("HostilePursuitRegistry"))
local Activity = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorActivityPolicy"))
local Scheduler = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorAIScheduler"))
local PoseBinding = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcPoseBinding"))
local MotionIntent = require(script.Parent:WaitForChild("NpcMotionIntent"))
local Tracks = require(script.Parent:WaitForChild("NpcAnimationTracks"))
local NpcCombatRecovery = require(script.Parent:WaitForChild("NpcCombatRecovery"))
local Facing = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorFacingTracker"))
local HomeLeash = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorHomeLeash"))
local GameOptions = require(Shared:WaitForChild("GameOptions"))

local ActorRoot = script.Parent.Parent:WaitForChild("actor")
local MonsterRoot = script.Parent.Parent:WaitForChild("monster")
local Executor = require(ActorRoot:WaitForChild("ActorAttackExecutor"))
local Navigation = require(MonsterRoot:WaitForChild("MonsterNavigationDispatch"))
local TargetPolicy = require(MonsterRoot:WaitForChild("MonsterTargetPolicy"))
local Trace = require(MonsterRoot:WaitForChild("MonsterNavigationTrace"))
local NpcCombatAIService = {}
local agents: {[Model]: any} = {}
local started = false
local rng = Random.new()
local TICK_SECONDS = 0.1
local decisionEpoch = 0
local AttackPolicy -- assigned once after domain lifecycle functions

local function finite(value: any, fallback: number): number
    local v = tonumber(value)
    return if v and v == v and v ~= math.huge and v ~= -math.huge then v else fallback
end

local function setState(agent: any, name: string)
    if agent.state == name then return end
    agent.state = name
    agent.model:SetAttribute("NpcAIState", name)
end

local function stopAttack(agent: any)
    Facing.Stop(agent.model)
    Executor.ClearPursuit(agent, AttackPolicy)
    if agent.attacking then
        agent.attackSerial += 1 -- invalidate pending timed hit and completion callbacks
        agent.attacking = false
        if agent.presentation then agent.presentation.EndAttack() end
    end
end

-- Home is an authored spawn pose, not the last combat position.
-- Pin stationary NPCs so walking players cannot physically shove shopkeepers.
local function pinAtRest(agent: any, pin: boolean)
    if agent.root.Anchored == pin then return end
    if pin then
        agent.root.AssemblyLinearVelocity = Vector3.zero
        agent.root.AssemblyAngularVelocity = Vector3.zero
    end
    agent.root.Anchored = pin
    if not pin then
        pcall(function() agent.root:SetNetworkOwner(nil) end)
        -- A Humanoid can remain in FallingDown while its root was anchored.
        -- Explicitly resume grounded navigation before pursuit/attack movement;
        -- changing CFrame or HipHeight here would shift the authored spawn.
        agent.humanoid:ChangeState(Enum.HumanoidStateType.Running)
    end
end

local function clearTarget(agent: any)
    stopAttack(agent)
    Navigation.StopNavigation(agent)
    agent.motion.SetCombatMoving(false)
    agent.motion.SetReturnMoving(false)
    agent.motion.SetCombatActive(false)
    agent.target = nil
    HostilePursuitRegistry.Clear(agent.model)
    agent.model:SetAttribute("NpcTargetUserId", 0)
    if agent.model.Parent then CombatStateService.Clear(agent.model) end
end

-- Target eliminated: retain combat stance for two seconds, WITHOUT a target.
-- Re-engagement is allowed during recovery; no delayed callbacks can survive it.
local function beginRecovery(agent: any)
    stopAttack(agent)
    Navigation.StopNavigation(agent)
    agent.target = nil
    HostilePursuitRegistry.Clear(agent.model)
    agent.model:SetAttribute("NpcTargetUserId", 0)
    agent.motion.SetCombatMoving(false)
    agent.motion.SetReturnMoving(false)
    agent.motion.SetReturnActive(false)
    agent.motion.SetCombatActive(true)
    if agent.model.Parent then CombatStateService.Activate(agent.model) end
    agent.returnAt = agent.recovery:Begin(agent.targetKilledAt or os.clock())
    agent.targetKilledAt = nil
    agent.model:SetAttribute("NpcReturnAt", agent.returnAt)
    setState(agent, "Recover")
    pinAtRest(agent, true)
end

local function startReturn(agent: any, targetKilled: boolean)
    if targetKilled then
        beginRecovery(agent)
        return
    end
    agent.recovery:Cancel()
    agent.returning = true
    -- Mark the return lifecycle BEFORE clearing combat so idle_special stays
    -- suppressed until the authored home pose has been restored.
    agent.motion.SetReturnActive(true)
    clearTarget(agent)
    agent.returnAt = 0
    agent.model:SetAttribute("NpcReturnAt", 0)
    setState(agent, "ReturnWait")
    pinAtRest(agent, true)
end

local function enterCombat(agent: any, target: Model)
    agent.recovery:Cancel()
    agent.targetKilledAt = nil
    clearTarget(agent)
    agent.returnAt = 0
    agent.target = target
    agent.returning = false
    agent.lastDamageAt = os.clock()
    HostilePursuitRegistry.SetTarget(agent.model, target)
    pinAtRest(agent, false)
    local player = game:GetService("Players"):GetPlayerFromCharacter(target)
    agent.model:SetAttribute("NpcTargetUserId", if player then player.UserId else 0)
    setState(agent, "Chase")
    CombatStateService.Activate(agent.model)
    agent.motion.SetCombatActive(true)
    agent.motion.SetReturnActive(false)
end

local function returnHome(agent: any, now: number)
    if now < agent.returnAt then
        setState(agent, "ReturnWait")
        agent.motion.SetReturnMoving(false)
        pinAtRest(agent, true)
        return
    end
    local distance = TargetPolicy.HorizontalDistance(agent.root.Position, agent.home.Position)
    if distance <= 0.8 and math.abs(agent.root.Position.Y - agent.home.Position.Y) <= 2 then
        Navigation.StopNavigation(agent)
        -- Snap only at navigation tolerance, restoring the exact authored yaw.
        agent.root.CFrame = agent.home
        agent.motion.SetReturnMoving(false)
        setState(agent, "Idle")
        agent.returning = false
        pinAtRest(agent, true)
        agent.motion.SetReturnActive(false)
        return
    end
    pinAtRest(agent, false)
    setState(agent, "Return")
    agent.motion.SetReturnMoving(true)
    local speed = NpcMovementPolicy.SpeedFor(agent.model:GetAttribute("RunSpeed"), "Peace")
    if Navigation.NavigateTo(agent, agent.home.Position, speed) == "StuckTimeout" then agent.resetAtHome() end
end

-- NPC keeps its authored home and retaliation policy, but uses the SAME
-- navigation backend, obstacle/Hit checks and attack executor as monsters.
local function chaseTarget(agent: any, targetRoot: BasePart)
    setState(agent, "Chase")
    local result = Navigation.NavigateTo(agent, targetRoot.Position, Navigation.RunSpeedStuds(agent))
    if result == "StuckTimeout" then startReturn(agent, false); return end
    local state = agent.recoveryNavigation
    agent.motion.SetCombatMoving(not state or (state.mode ~= "Retry" and state.mode ~= "BlockedWait"))
end

local AttackMovement = table.freeze({
    RunSpeedStuds = Navigation.RunSpeedStuds,
    StopNavigation = function(agent)
        Navigation.StopNavigation(agent)
        agent.motion.SetCombatMoving(false)
    end,
})
AttackPolicy = table.freeze({
    prefix = "Npc", lastDamageAttribute = "NpcLastAttackDamage", target = TargetPolicy, trace = Trace,
    SetState = setState,
    PlayAttack = function(agent, row, percent)
        agent.model:SetAttribute("NpcAttackClipId", tostring(row.clipId or ""))
        agent.presentation.StartAttack(row, percent)
    end,
    StopAttack = function(agent)
        if agent.presentation then agent.presentation.EndAttack() end
    end,
    PublishPursuitSpeed = function(agent, multiplier)
        local scale = AnimationSpeedScaling.ResolveScaleForAnimation(agent.model, agent.pursuitChannel,
            agent.model:GetAttribute("NpcAttackPursuitAnimationId")) * multiplier
        local old = tonumber(agent.model:GetAttribute("NpcAttackPursuitPlaybackSpeed")) or 0
        if math.abs(scale - old) >= .025 then agent.model:SetAttribute("NpcAttackPursuitPlaybackSpeed", scale) end
    end,
    OnHit = function(agent, damage, killed)
        if damage > 0 then agent.lastDamageAt = os.clock() end
        if killed then agent.targetKilledAt = os.clock() end
    end,
    OnFinish = function(agent, target)
        if agent.target ~= target then return end
        if not TargetPolicy.IsValid(target) then
            startReturn(agent, true)
        else
            agent.model:SetAttribute("NpcAttackPhase", "Cooldown")
            Scheduler.Wake(agent)
        end
    end,
})

local function beginAttack(agent: any, target: Model)
    if not agent.poseBinding:IsReady() or agent.attacking or os.clock() < agent.nextAttackAt then return end
    local weightedRows = {}
    for _, candidate in ipairs(agent.attackRows) do table.insert(weightedRows, {row = candidate}) end
    local selection = WeightedAnimationChoice.Select(weightedRows, rng)
    local row = selection and selection.row
    if not row then return end
    local scaling = AnimationSpeedScaling.ResolveDetailsForModel(agent.model, "attack", nil, row.animationId)
    local percent = if scaling.hasRule then scaling.percent else math.clamp(finite(agent.model:GetAttribute("AttackSpeed"), 100), 1, 400)
    local timing = AttackTimelineConfig.ResolveRuntime(row.clipId, percent)
    if not timing then
        -- Current NPC clips have no authored Hit timeline. Keep the existing
        -- midpoint fallback, based on the actual loaded one-shot clip length.
        -- No new damage timer or synthetic clip duration is introduced.
        local length = agent.presentation.AttackLength(row)
        if not length or length <= 0 then return end
        local duration = math.max(.05, length / math.max(.01, percent / 100))
        timing = {duration = duration + AttackTimelineConfig.EndGuardSeconds, events = {Hit = {time = duration * .5}}}
    end
    Executor.Begin(agent, target, row, percent, timing, AttackMovement, AttackPolicy, timing.duration, false)
end

local function tickAgent(agent: any, now: number)
    if not agent.active or not agent.model.Parent or agent.model:GetAttribute("LifeState") ~= "Alive" then return end
    -- Crossing the authored boundary despawns this incarnation and creates one
    -- fresh NPC at the exact registered pose (population owner performs reset).
    if HomeLeash.Outside(agent.home.Position, agent.root.Position, agent.homeRadius) then
        agent.resetAtHome()
        return
    end
    if agent.target and not Navigation.IsBlockedRetreating(agent) and HomeLeash.NoDamageTimeout(agent.lastDamageAt, now, GameOptions.HostileNoDamageReturnSeconds()) then
        startReturn(agent, false)
    end
    if agent.recovery:Pending() then
        if agent.recovery:Ready(now) then
            -- Exactly two seconds after target loss, clear combat and walk home.
            startReturn(agent, false)
        else
            return -- combat_idle with no target; never chase a dead character
        end
    end
    if not agent.retaliate then
        if agent.target then startReturn(agent, false) end
        return
    end
    -- A running attack owns its lifecycle until the clip completes, even if
    -- the Hit event kills the target or another player damages this NPC.
    if agent.attacking then return end
    local target = agent.target
    if target then
        local targetRoot = TargetPolicy.RootOf(target)
        if not targetRoot or not TargetPolicy.IsValid(target) then
            startReturn(agent, true)
            return -- do not enter Return while the combat recovery gate is pending
        elseif HomeLeash.Outside(agent.home.Position, targetRoot.Position, agent.homeRadius) then
            startReturn(agent, false)
            target = nil
        end
    end
    if not target then
        if agent.state ~= "Idle" then returnHome(agent, now) end
        return
    end
    if agent.model:GetAttribute("InCombat") ~= true then
        agent.model:SetAttribute("InCombat", true)
        agent.model:SetAttribute("CombatState", "Combat")
    end
    if agent.attacking then return end
    local targetRoot = TargetPolicy.RootOf(target)
    if not targetRoot then startReturn(agent, true); return end
    if TargetPolicy.CanBeginTargetedCast(agent, target) then
        beginAttack(agent, target)
    else
        chaseTarget(agent, targetRoot)
    end
end

local function onDamage(attacker: Model?, target: Model, attempted: number, applied: number)
    local agent = agents[target]
    if not agent or not agent.active or not agent.retaliate
        or agent.model:GetAttribute("LifeState") ~= "Alive" or attempted <= 0 then return end
    if not attacker or not game:GetService("Players"):GetPlayerFromCharacter(attacker) then return end
    local root = TargetPolicy.RootOf(attacker)
    if applied > 0 then
        agent.lastDamageAt = os.clock()
        Navigation.NotifyDamage(agent, attacker)
    end
    if root and TargetPolicy.IsValid(attacker) and TargetPolicy.AllowsTarget(agent, attacker)
        and agent.attackRadius > 0 then
        -- Preserve an in-flight attack, like the monster attack owner does.
        -- Repeated strikes from the same player must not reset its animation.
        if agent.attacking then return end
        if agent.target == attacker then return end
        enterCombat(agent, attacker)
    end
end

function NpcCombatAIService.Bind(model: Model, root: BasePart, resetAtHome: () -> ()): any?
    local existing = agents[model]
    if existing then return nil end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if not humanoid then return nil end
    local definition = (NpcRegistry.npcs or {})[tostring(model:GetAttribute("NpcSlug") or "")]
    local behavior = definition and definition.behavior or {}
    local retaliate = behavior.retaliateWhenAttacked == true
    local homeRadius = math.clamp(finite(model:GetAttribute("NpcHomeRadiusStuds"), 16), 1, 10000)
    local attackRadius = math.max(0, finite(behavior.attackRadiusStuds, 3))
    local profile = (NpcAnimationRegistry.profiles or {})[tostring(model:GetAttribute("NpcSlug") or "")]
    local weaponSet = tostring(model:GetAttribute("NpcWeaponSet") or "unarmed")
    local home = root.CFrame
    local poseBinding = PoseBinding.new()
    local agent = {
        model = model, root = root, humanoid = humanoid, poseBinding = poseBinding,
        motion = MotionIntent.new(poseBinding),
        attackPursuit = Executor.NewPursuit(root, humanoid), attackPursuitActive = false,
        spawnCenter = home.Position, returning = false, target = nil, state = "Idle",
        targetAllowed = function(current, position)
            return not HomeLeash.Outside(current.spawnCenter, position, current.homeRadius)
                and not HomeLeash.Outside(current.spawnCenter, current.root.Position, current.homeRadius)
        end,
        retaliate = retaliate, homeRadius = homeRadius, attackRadius = attackRadius,
        resetAtHome = resetAtHome, lastDamageAt = 0,
        recovery = NpcCombatRecovery.new(), returnAt = 0, home = home,
        attackRows = Tracks.PublishedRows(profile, "attack", weaponSet),
        attacking = false, active = true, attackSerial = 0, nextAttackAt = 0, attackEndsAt = 0,
        targetKilledAt = nil,
    }
    Navigation.Initialize(agent)
    agents[model] = agent
    model:SetAttribute("NpcAIState", "Idle")
    model:SetAttribute("NpcTargetUserId", 0)
    model:SetAttribute("NpcAttackPhase", "")
    model:SetAttribute("NpcRetaliateWhenAttacked", retaliate)
    model:SetAttribute("NpcHomeLeashStuds", homeRadius)
    model:SetAttribute("NpcAttackRadius", attackRadius)
    model:SetAttribute("NpcAttackPursuitActive", false)
    model:SetAttribute("NpcAttackPursuitMode", NpcMovementPolicy.ModeFor("Combat"))
    model:SetAttribute("NpcAttackPursuitAnimationId", "")
    model:SetAttribute("NpcAttackPursuitPlaybackSpeed", 1)
    model:SetAttribute("NpcAttackPursuitPhase", rng:NextNumber(0, 0.999))
    local movementSlot = string.lower(NpcMovementPolicy.ModeFor("Combat"))
    local rows = Tracks.PublishedRows(profile, movementSlot, weaponSet)
    if #rows == 0 then
        movementSlot = "walk" -- published-clip fallback; not a change to combat speed
        rows = Tracks.PublishedRows(profile, movementSlot, weaponSet)
    end
    agent.pursuitChannel = movementSlot
    local row = rows[1]
    if row then
        model:SetAttribute("NpcAttackPursuitAnimationId", tostring(row.assetId or tostring(row.animationId):match("(%d+)$") or ""))
    end
    pinAtRest(agent, true)
    local delay = TICK_SECONDS - (os.clock() - decisionEpoch) % TICK_SECONDS
    if Activity.Enabled then
        local function wake() Scheduler.Wake(agent) end
        agent.activityConnections = {
            model:GetAttributeChangedSignal("InCombat"):Connect(wake),
            model:GetAttributeChangedSignal("LifeState"):Connect(wake),
            root:GetPropertyChangedSignal("Anchored"):Connect(wake),
            root:GetPropertyChangedSignal("CFrame"):Connect(wake),
        }
    end
    Scheduler.Register(agent, TICK_SECONDS, delay, tickAgent, nil, true, if Activity.Enabled then Activity.NpcDelay else nil)
    return poseBinding:Begin()
end

-- The spawner owns presentation/death disposal. AI only borrows a real
-- presentation while registered and may reject a late result after unbind.
function NpcCombatAIService.AttachPresentation(model: Model, ticket: any, presentation: any): boolean
    local agent = agents[model]
    if not agent or not agent.active or not model.Parent or model:GetAttribute("LifeState") ~= "Alive" then return false end
    if not agent.poseBinding:Commit(ticket, presentation) then return false end
    agent.presentation = presentation
    local ok, err = pcall(agent.motion.Replay)
    if not ok then
        agent.poseBinding:Release()
        agent.presentation = nil
        warn("[game1][npc] pose intent replay failed: " .. tostring(err))
        return false
    end
    Scheduler.Wake(agent)
    return true
end

function NpcCombatAIService.BeginPresentation(model: Model): any?
    local agent = agents[model]
    if not agent or not agent.active or model:GetAttribute("LifeState") ~= "Alive" then return nil end
    return agent.poseBinding:Begin()
end

function NpcCombatAIService.DetachPresentation(model: Model)
    local agent = agents[model]
    if not agent then return end
    agent.poseBinding:Release()
    agent.presentation = nil
end

function NpcCombatAIService.Unbind(model: Model)
    local agent = agents[model]
    if not agent then return end
    agent.active = false
    agent.poseBinding:Close()
    agent.presentation = nil
    Scheduler.Remove(agent)
    for _, connection in ipairs(agent.activityConnections or {}) do connection:Disconnect() end
    agent.activityConnections = nil
    HostilePursuitRegistry.Clear(model)
    agent.recovery:Cancel()
    agent.attackSerial += 1
    Facing.Stop(agent.model)
    Executor.ClearPursuit(agent, AttackPolicy)
    Navigation.StopNavigation(agent)
    agents[model] = nil
    -- Do not call presentation methods after its lifecycle has been disposed.
end

function NpcCombatAIService.Start()
    if started then return end
    started = true
    decisionEpoch = os.clock()
    DamageSignals.Event:Connect(onDamage)
    Navigation.Prepare() -- idempotent shared rescue graph
    print("[M701][npc-ai] shared MNPC attack/navigation ready")
end

return table.freeze(NpcCombatAIService)
