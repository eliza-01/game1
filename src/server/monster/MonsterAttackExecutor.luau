-- Monster normal-attack policy. Shared ActorAttackExecutor owns actual execution.
local Trace = require(script.Parent:WaitForChild("MonsterNavigationTrace"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local AttackTiming = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorAttackTiming"))
local AnimationSpeedScaling = require(Shared:WaitForChild("animation"):WaitForChild("AnimationSpeedScaling"))
local TargetPolicy = require(script.Parent:WaitForChild("MonsterTargetPolicy"))
local CombatState = require(script.Parent:WaitForChild("MonsterCombatState"))
local Presentation = require(script.Parent:WaitForChild("MonsterCombatPresentation"))
local Retreat = require(script.Parent:WaitForChild("MonsterRangedRetreat"))
local Special = require(script.Parent:WaitForChild("MonsterSkillCast"))
local Executor = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorAttackExecutor"))
local MonsterAttackExecutor = {}
MonsterAttackExecutor.PursuitSpeedMultiplier = Executor.PursuitSpeedMultiplier
local function finite(value: any, fallback: number): number
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end
local Policy = table.freeze({
    prefix = "Monster", lastDamageAttribute = "LastMonsterAttackDamage", target = TargetPolicy, trace = Trace,
    SetState = CombatState.SetState, PlayAttack = Presentation.PlayAttack, StopAttack = Presentation.StopAttack,
    PublishPursuitSpeed = Presentation.PublishAttackPursuitPlaybackSpeed,
    OnFinish = function(agent, target)
        if agent.target == target and TargetPolicy.IsValid(target) and TargetPolicy.IsAggressive(agent) then
            agent.model:SetAttribute("MonsterAttackPhase", "Cooldown")
            Presentation.PlayCombatIdle(agent)
        end
    end,
})

function MonsterAttackExecutor.Begin(agent: any, target: Model, movement: any, random: Random)
    if not agent.poseBinding:IsReady() then return end
    if agent.attacking or os.clock() < agent.nextAttackAt then return end
    if Special.TryBegin(agent,target) then return end
    local row = Presentation.WeightedRow(agent.attackRows, random)
    if not row then return end
    local percent = AnimationSpeedScaling.ResolveForAnimation(agent.model, "attack", row.animationId)
    -- A bound monster must consume its Database AS even when the authored
    -- clip has no AttackSpeed scaling rule (the current Gremlin attack).
    local rule = AnimationSpeedScaling.RuleForAnimation(agent.model, "attack", row.animationId)
    if tostring(agent.model:GetAttribute("MonsterBalanceId") or "") ~= ""
        and (not rule or rule.stat ~= "AttackSpeed") then
        percent = math.clamp(percent * finite(agent.model:GetAttribute("AttackSpeed"), 100) / 100, 1, 400)
    end
    percent = math.clamp(percent * finite(agent.model:GetAttribute("SkillAttackSpeedMultiplier"), 1), 1, 400)
    local nativeLength
    if agent.model:GetAttribute("Game1MnpcVisualKind") == "NPC" then
        nativeLength = function(clip) return Presentation.AttackLength(agent, clip) end
    end
    local timing = AttackTiming.Resolve(row, percent, nativeLength)
    if not timing then return end

    local cycleDuration = timing.duration
    local ranged = Retreat.IsRanged(agent.model)
    if ranged then
        -- Reserve a portion of the existing cycle, not a new cooldown.
        local fittedPercent = Retreat.FitPercent(timing, percent)
        local fittedTiming = AttackTiming.Resolve(row, fittedPercent, nativeLength)
        if fittedTiming then
            timing = fittedTiming
            percent = fittedPercent
        end
    end
    return Executor.Begin(agent, target, row, percent, timing, movement, Policy, cycleDuration, ranged)
end

MonsterAttackExecutor.NewPursuit = Executor.NewPursuit
function MonsterAttackExecutor.ClearPursuit(agent)
    Executor.ClearPursuit(agent, Policy)
end
return table.freeze(MonsterAttackExecutor)
