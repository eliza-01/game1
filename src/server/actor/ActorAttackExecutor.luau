-- Shared MNPC normal attack execution. Domain adapters own selection, presentation,
-- encounter policy and recovery. One serial, one Hit, one finish, one pursuit.
local RunService = game:GetService("RunService")
local CombatRoot = script.Parent.Parent:WaitForChild("combat")
local ContactAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("CombatContactEvents"))
local DamageService = require(CombatRoot:WaitForChild("DamageService"))
local CombatFeedbackService = require(CombatRoot:WaitForChild("CombatFeedbackService"))
local HitEffectService = require(CombatRoot:WaitForChild("HitEffectService"))
local Facing = require(script.Parent:WaitForChild("ActorFacingTracker"))
local AttackPursuit = require(script.Parent:WaitForChild("ActorAttackPursuit"))
local Executor = {}
Executor.PursuitSpeedMultiplier = 1.65

local function finite(value, fallback)
    local n = tonumber(value)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return fallback
end

function Executor.ClearPursuit(agent, policy)
    agent.attackPursuit:Stop()
    if agent.attackPursuitActive then
        agent.attackPursuitActive = false
        agent.model:SetAttribute(policy.prefix .. "AttackPursuitActive", false)
    end
end

local function valid(agent, target, serial)
    return agent.active and agent.attacking and agent.attackSerial == serial
        and agent.target == target and agent.model:GetAttribute("LifeState") == "Alive"
end

local function maintainPursuit(agent, target, serial, movement, policy)
    task.spawn(function()
        local nextObstacleCheck, clear = 0, true
        while valid(agent, target, serial) do
            local liveRoot = policy.target.RootOf(target)
            if not policy.target.IsValid(target) or not liveRoot or not policy.target.AllowsTarget(agent, target) then
                Executor.ClearPursuit(agent, policy)
                return
            end
            local now = os.clock()
            if now >= nextObstacleCheck then
                nextObstacleCheck = now + .2
                clear = policy.target.MeleeObstacleClear(agent, target)
                if policy.trace then policy.trace.Changed(agent, "ATTACK_PURSUIT_CLEAR", tostring(clear)) end
            end
            if clear then
                local runSpeed = movement.RunSpeedStuds(agent)
                local pursuing, speed = agent.attackPursuit:Step(liveRoot, policy.target.AttackRadius(agent), runSpeed * Executor.PursuitSpeedMultiplier)
                if pursuing then
                    if not agent.attackPursuitActive then
                        agent.attackPursuitActive = true
                        agent.model:SetAttribute(policy.prefix .. "AttackPursuitActive", true)
                    end
                    policy.PublishPursuitSpeed(agent, speed / math.max(.001, runSpeed))
                else
                    Executor.ClearPursuit(agent, policy)
                end
            else
                Executor.ClearPursuit(agent, policy)
            end
            RunService.Heartbeat:Wait()
        end
        -- An old worker must never stop the next attack's pursuit.
        if agent.attackSerial == serial then Executor.ClearPursuit(agent, policy) end
    end)
end

function Executor.NewPursuit(root, humanoid)
    return AttackPursuit.new(root, humanoid)
end

-- The resolved timing is supplied by the caller: authored timeline when
-- available, existing NPC clip-length fallback otherwise. No animation markers
-- or client callbacks own gameplay damage.
function Executor.Begin(agent, target, row, percent, timing, movement, policy, cycleDuration, ranged)
    if not agent.poseBinding:IsReady() or not agent.active or agent.attacking
        or agent.target ~= target or os.clock() < agent.nextAttackAt or not timing
        or agent.model:GetAttribute("LifeState") ~= "Alive" then return false end
    if policy.trace then policy.trace.Event(agent, "ATTACK_BEGIN", tostring(target)) end
    agent.attacking = true
    Facing.Track(agent.model, agent.root, agent.humanoid, target, policy.target.RootOf, true)
    agent.attackSerial = agent.attackSerial + 1
    local serial = agent.attackSerial
    local weaponType = agent.model:GetAttribute("NpcWeaponType") or "hands"
    local duration = math.max(.05, finite(timing.duration, .05))
    local now = os.clock()
    agent.attackEndsAt = now + duration
    agent.nextAttackAt = agent.attackEndsAt
    if ranged then
        agent.nextAttackAt = now + math.max(duration, cycleDuration)
        agent.retreatPending = agent.nextAttackAt > agent.attackEndsAt + .1
    end
    policy.SetState(agent, "Attack")
    movement.StopNavigation(agent)
    policy.PlayAttack(agent, row, percent)
    agent.model:SetAttribute(policy.prefix .. "AttackPhase", "Windup")
    local special = timing.debuff ~= nil and policy.BeginSpecial ~= nil and policy.OnSpecialHit ~= nil
    if special then policy.BeginSpecial(agent,timing) end
    if not ranged then maintainPursuit(agent, target, serial, movement, policy) end

    local hit = timing.events and timing.events.Hit
    local hitTime = math.clamp(finite(hit and hit.time, duration * .5), 0, duration)
    task.delay(hitTime, function()
        if special then
            if not agent.active or not agent.attacking or agent.attackSerial ~= serial then return end
            local connects = valid(agent,target,serial) and policy.target.AttackStillConnects(agent,target)
            local applied = policy.OnSpecialHit(agent,target,timing,connects)
            agent.model:SetAttribute(policy.lastDamageAttribute, 0)
            agent.model:SetAttribute(policy.prefix .. "AttackPhase", applied and "Debuff" or "Miss")
            return
        end
        if not valid(agent, target, serial) then return end
        local connects = if policy.NormalHitConnects then policy.NormalHitConnects(agent, target) else policy.target.AttackStillConnects(agent, target)
        if connects then
            local damage, killed, accepted = DamageService.Apply(agent.model, target, finite(agent.model:GetAttribute("Damage"), 0) * finite(agent.model:GetAttribute("SkillDamageMultiplier"), 1))
            local root = policy.target.RootOf(target)
            if accepted and root then ContactAudio.Actor(root.Position, weaponType) end
            HitEffectService.Publish(agent.model, target, target:GetAttribute("LastCritical") == true, root and root.Position or nil)
            agent.model:SetAttribute(policy.lastDamageAttribute, damage)
            agent.model:SetAttribute(policy.prefix .. "AttackPhase", damage > 0 and "Hit" or "Miss")
            if damage <= 0 then CombatFeedbackService.PublishMissOverPlayer(target) end
            if policy.OnHit then policy.OnHit(agent, damage, killed) end
            if killed then Executor.ClearPursuit(agent, policy) end
        else
            agent.model:SetAttribute(policy.lastDamageAttribute, 0)
            agent.model:SetAttribute(policy.prefix .. "AttackPhase", "Miss")
            CombatFeedbackService.PublishMissOverPlayer(target)
        end
    end)
    task.delay(duration, function()
        if not agent.active or agent.attackSerial ~= serial then return end
        agent.attacking = false
        agent.attackEndsAt = 0
        Facing.Stop(agent.model)
        Executor.ClearPursuit(agent, policy)
        policy.StopAttack(agent)
        policy.OnFinish(agent, target)
    end)
    return true
end
return table.freeze(Executor)
