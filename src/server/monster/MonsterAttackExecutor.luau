-- Monster normal-attack policy. Shared ActorAttackExecutor owns actual execution.
local Trace = require(script.Parent:WaitForChild("MonsterNavigationTrace"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Timeline = require(Shared:WaitForChild("combat"):WaitForChild("AttackTimelineConfig"))
local Cadence = require(Shared:WaitForChild("combat"):WaitForChild("MonsterAttackCadence"))
local Navigation = require(script.Parent:WaitForChild("MonsterNavigationDispatch"))
local TargetPolicy = require(script.Parent:WaitForChild("MonsterTargetPolicy"))
local CombatState = require(script.Parent:WaitForChild("MonsterCombatState"))
local Presentation = require(script.Parent:WaitForChild("MonsterCombatPresentation"))
local Retreat = require(script.Parent:WaitForChild("MonsterRangedRetreat"))
local Executor = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorAttackExecutor"))
local Debuffs = require(script.Parent:WaitForChild("MonsterDebuffAttack"))
local MonsterAttackExecutor = {}
MonsterAttackExecutor.PursuitSpeedMultiplier = Executor.PursuitSpeedMultiplier
local Policy = table.freeze({
    prefix = "Monster", lastDamageAttribute = "LastMonsterAttackDamage", target = TargetPolicy, trace = Trace,
    SetState = CombatState.SetState, PlayAttack = Presentation.PlayAttack, StopAttack = Presentation.StopAttack,
    PublishPursuitSpeed = Presentation.PublishAttackPursuitPlaybackSpeed,
    NormalHitConnects = TargetPolicy.CommittedAttackConnects,
    BeginSpecial = Debuffs.Begin,
    OnSpecialHit = function(agent, target, timing, connects)
        return Debuffs.Hit(agent,target,timing,connects,timing.debuffRandom)
    end,
    OnFinish = function(agent, target)
        Debuffs.Cancel(agent)
        if agent.target == target and TargetPolicy.IsValid(target) and TargetPolicy.IsAggressive(agent) then
            agent.model:SetAttribute("MonsterAttackPhase", "Cooldown")
            Presentation.PlayCombatIdle(agent)
        end
    end,
})

-- Lifecycle cancellation is separate from pending attack preparation.
MonsterAttackExecutor.CancelCast = Debuffs.Cancel

-- Invalidate a waiting normal attack without affecting a live attack or skill.
function MonsterAttackExecutor.CancelPending(agent: any)
    local pending = agent.pendingNormalAttack
    if not pending then return end
    agent.pendingNormalAttack = nil
    if not agent.attacking then Executor.ClearPursuit(agent, Policy) end
    if agent.model.Parent and agent.model:GetAttribute("MonsterAttackPhase") == "Prepare" then
        agent.model:SetAttribute("MonsterAttackPhase", "")
    end
end

local function validPending(agent, target, ticket, checkRange)
    local model = agent.model
    if agent.pendingNormalAttack ~= ticket or not agent.active or not model.Parent
        or model:GetAttribute("LifeState") ~= "Alive" or model:GetAttribute("SkillStunned") == true
        or model:GetAttribute("MonsterSpawning") == true or agent.attacking or agent.target ~= target
        or (tonumber(model:GetAttribute("SkillStunEpoch")) or 0) ~= ticket.stunEpoch
        or not agent.poseBinding:IsReady() or not TargetPolicy.IsValid(target)
        or not TargetPolicy.AllowsTarget(agent, target) then return false end
    if not checkRange then return true end
    -- Ranged debug rigs without navigation historically bypass the LOS query,
    -- but still need live range and target checks.
    if not Navigation.Enabled(agent) and Retreat.IsRanged(model) then
        local root = TargetPolicy.RootOf(target)
        return root ~= nil and TargetPolicy.HorizontalDistance(agent.root.Position, root.Position) <= TargetPolicy.AttackRadius(agent)
            and math.abs(root.Position.Y - agent.root.Position.Y) <= 5
    end
    return TargetPolicy.CanBeginTargetedCast(agent, target)
end

-- The existing AI tick owns preparation movement. Reuse the same pursuit
-- controller as the attack animation, but keep normal run/idle presentation.
function MonsterAttackExecutor.StepPreparation(agent, target, movement): boolean
    local ticket = agent.pendingNormalAttack
    if not ticket or Retreat.IsRanged(agent.model) then return false end
    if not validPending(agent, target, ticket, false) then
        MonsterAttackExecutor.CancelPending(agent)
        return true
    end
    local root = TargetPolicy.RootOf(target)
    if root and TargetPolicy.MeleeObstacleClear(agent, target) then
        local runSpeed = movement.RunSpeedStuds(agent)
        local moving, speed = agent.attackPursuit:Step(root, TargetPolicy.AttackRadius(agent), runSpeed)
        if moving then
            Presentation.PlayRun(agent, speed / math.max(.001, runSpeed))
            return true
        end
    end
    Executor.ClearPursuit(agent, Policy)
    Presentation.PlayCombatIdle(agent)
    return true
end

local function resolveTiming(agent, row, duration)
    local timing = Timeline.ResolveForDuration(row.clipId, duration)
    if timing then return timing end
    if agent.model:GetAttribute("Game1MnpcVisualKind") ~= "NPC" then return nil end
    local length = Presentation.AttackLength(agent, row)
    if not length or length <= 0 or duration <= Timeline.EndGuardSeconds then return nil end
    local playback = duration - Timeline.EndGuardSeconds
    local speed = length / playback
    return {duration=duration, playbackDuration=playback, playbackSpeed=speed,
        animationSpeedPercent=speed*100, events={Hit={time=playback*0.5}}}
end

function MonsterAttackExecutor.Begin(agent: any, target: Model, movement: any, random: Random)
    if agent.pendingNormalAttack then return end
    if not agent.active or not agent.poseBinding:IsReady() or agent.attacking
        or agent.model:GetAttribute("SkillStunned") == true or os.clock() < agent.nextAttackAt then return end
    local row = Presentation.WeightedRow(agent.attackRows, random)
    if not row then return end
    local ranged = Retreat.IsRanged(agent.model)
    local cadence = Cadence.Resolve(agent.model:GetAttribute("AttackSpeed"),
        agent.model:GetAttribute("SkillAttackSpeedMultiplier"), agent.model:GetAttribute("AttackDelayMs"), ranged)
    local timing = resolveTiming(agent, row, cadence.attack)
    if not timing then return end
    local ticket = {target=target, stunEpoch=tonumber(agent.model:GetAttribute("SkillStunEpoch")) or 0}
    agent.pendingNormalAttack = ticket
    agent.model:SetAttribute("MonsterAttackPhase", "Prepare")
    local function start()
        if not validPending(agent, target, ticket, true) then
            if agent.pendingNormalAttack == ticket then MonsterAttackExecutor.CancelPending(agent) end
            return
        end
        agent.pendingNormalAttack = nil
        -- Selection happens once, immediately before the attack begins.
        local choice = Debuffs.Select(agent,target,random)
        local special = choice and Debuffs.Timing(timing,choice)
        local resolved = special or timing
        if special then special.debuffRandom = random end
        -- Keep the original post-Hit recovery and ranged-retreat budgets.
        local remaining = resolved.duration + (cadence.remaining-timing.duration)
        Executor.Begin(agent, target, row, resolved.animationSpeedPercent, resolved, movement, Policy, remaining, ranged)
    end
    if cadence.delay <= 0 then
        start()
    else
        if not ranged then MonsterAttackExecutor.StepPreparation(agent, target, movement) end
        task.delay(cadence.delay, start)
    end
end

MonsterAttackExecutor.NewPursuit = Executor.NewPursuit
function MonsterAttackExecutor.ClearPursuit(agent)
    Executor.ClearPursuit(agent, Policy)
end
return table.freeze(MonsterAttackExecutor)
