-- Optional replacement for one ordinary monster attack. Shared SkillEffects
-- owns effect lifetime, and the existing ActorAttackExecutor owns the Hit.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Effects = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("SkillEffects"))
local Presentation = require(script.Parent:WaitForChild("MonsterCombatPresentation"))
local Debuffs = {}
function Debuffs.Select(agent, target, random)
    local model = agent.model
    local profiles = Balance.MonsterDebuffs(tostring(model:GetAttribute("MonsterBalanceId") or ""))
    if #profiles == 0 or not Effects.CanCast(model) then return nil end
    -- Absolute mutually exclusive probabilities. An already-applied choice
    -- falls back to a normal attack, not a second selection.
    local roll = random:NextNumber(0,100)
    local boundary = 0
    for _, row in ipairs(profiles) do
        boundary += row.useChancePct
        if row.useChancePct > 0 and (roll < boundary or (boundary >= 100 and roll == 100)) then
            local skill = Balance.Skill(row.skillId)
            if skill and not Effects.IsActive(target, skill.effect) then
                return {row=row,skill=skill}
            end
            return nil
        end
    end
    return nil
end
function Debuffs.Timing(normal, choice)
    local hit = normal.events and normal.events.Hit
    if not hit or hit.time <= 0 or hit.time >= normal.duration then return nil end
    local seconds = choice.row.castMs / 1000
    local sourceTime = hit.sourceTime or hit.time * normal.playbackSpeed
    if sourceTime <= 0 or seconds <= 0 then return nil end
    local speed = sourceTime / seconds
    local recovery = normal.duration - hit.time
    return {
        duration=seconds+recovery,
        playbackDuration=seconds+normal.playbackDuration-hit.time,
        playbackSpeed=speed,
        animationSpeedPercent=speed*100,
        events={Hit={time=seconds,sourceTime=sourceTime}},
        recoverySpeed=normal.playbackSpeed,
        debuff=choice,
    }
end
function Debuffs.Begin(agent,timing)
    agent.debuffCast = {choice=timing.debuff,stunEpoch=tonumber(agent.model:GetAttribute("SkillStunEpoch")) or 0}
    local seconds = timing.events.Hit.time
    -- Single replicated snapshot: id, server-clock deadline and duration.
    agent.model:SetAttribute("MonsterDebuffCast", string.format("%s|%.6f|%.6f",
        timing.debuff.skill.id, Workspace:GetServerTimeNow()+seconds, seconds))
end
function Debuffs.Cancel(agent)
    if not agent.debuffCast then return end
    agent.debuffCast = nil
    agent.model:SetAttribute("MonsterDebuffCast", nil)
end
function Debuffs.Hit(agent,target,timing,connects,random)
    local cast = agent.debuffCast
    Debuffs.Cancel(agent)
    -- Always resume ordinary recovery speed, even when the target escaped
    -- or the cast was resisted. A failed cast never also deals normal damage.
    Presentation.AdjustAttackSpeed(agent,timing.recoverySpeed)
    if not cast or not connects or not Effects.CanCast(agent.model)
        or (tonumber(agent.model:GetAttribute("SkillStunEpoch")) or 0) ~= cast.stunEpoch
        or Effects.IsActive(target,cast.choice.skill.effect) then return false end
    local chance = cast.choice.row.applyChancePct
    if chance <= 0 or (chance < 100 and random:NextNumber(0,100) >= chance) then return false end
    local applied = Effects.Apply(agent.model,target,cast.choice.skill)
    if applied then agent.lastDamageAt = os.clock() end
    return applied
end
return table.freeze(Debuffs)
