--!strict
-- Server effect lifetime owner. One slot per effect and target; no infinite
-- refresh loops, client requests, or direct HP writes.
local Damage = require(script.Parent:WaitForChild("DamageService"))
local Isolation = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestIsolation"))
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Buffs = require(Shared:WaitForChild("combat"):WaitForChild("BuffDefinitions"))
local Stats = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterStatsService"))
local Healing = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterHealing"))
local Effects = {}
local connections = setmetatable({}, {__mode="k"})
local active = setmetatable({}, {__mode="k"})
local names = {poison="Poison",bleed="Bleed",slow="Slow",root="Root",stun="Stun",silence="Silence",might="Might",haste="Haste",earth="Earth",life="Life",wind="Wind"}
local function alive(model: Model): boolean
    return model.Parent ~= nil and model:GetAttribute("LifeState") == "Alive"
end
local function publish(model: Model, state: any)
    local effects = {}
    for effect in pairs(state) do
        table.insert(effects, state[effect].name or names[effect])
    end
    table.sort(effects)
    model:SetAttribute("ActiveSkillEffects", if #effects>0 then table.concat(effects," · ") else nil)
    local slow = state.slow
    model:SetAttribute("SkillMoveMultiplier", if state.root or state.stun then 0 elseif slow then 1-slow.power/100 else nil)
    model:SetAttribute("SkillStunned", if state.stun then true else nil)
    model:SetAttribute("SkillSilenced", if state.silence then true else nil)
    local player = Players:GetPlayerFromCharacter(model)
    -- Monsters consume the multiplier in their attack executor. Player damage
    -- is resolved by the existing stat service, never multiplied twice.
    model:SetAttribute("SkillDamageMultiplier", if state.might and not player then 1+state.might.power/100 else nil)
    if player then
        if state.might or state.earth or state.wind or state.haste then
            Stats.SetModifierSource(model, "skill-buffs", {
                DamagePercent=if state.might then state.might.power else 0,
                MaxHPPercent=if state.earth then state.earth.power else 0,
                RunSpeed=if state.wind then state.wind.power else 0,
                AttackSpeedPercent=if state.haste then state.haste.power else 0,
            })
        else
            Stats.ClearModifierSource(model,"skill-buffs")
        end
        model:SetAttribute("BuffGain_life", if state.life then state.life.power else nil)
        -- Publish end times after gains so the HUD can report actual stat deltas.
        for _, row in ipairs(Buffs.Rows) do
            local entry = state[row.effect]
            model:SetAttribute("BuffSkill_"..row.effect, if entry then entry.id else nil)
            model:SetAttribute("BuffUntil_"..row.effect, if entry then entry.expiresAt else nil)
        end
    elseif model:GetAttribute("Game1MonsterRuntime") == true then
        local baseHP = tonumber(model:GetAttribute("BaseMaxHP"))
        if baseHP then
            local maxHP = if state.earth then math.floor(baseHP*(1+state.earth.power/100)+.5) else baseHP
            model:SetAttribute("MaxHP",maxHP)
            local hp=tonumber(model:GetAttribute("HP")) or 0
            if hp>maxHP then model:SetAttribute("HP",maxHP) end
        end
        model:SetAttribute("SkillRunSpeedBonus",if state.wind then state.wind.power else nil)
    end
    model:SetAttribute("SkillAttackSpeedMultiplier", if state.haste and not player then 1+state.haste.power/100 else nil)
end
local function release(target: Model)
    active[target] = nil
    local watchers = connections[target]
    connections[target] = nil
    if watchers then for _, connection in ipairs(watchers) do connection:Disconnect() end end
end
function Effects.Clear(target: Model, preserveBuffs: boolean?)
    local state = active[target]
    if not state then return end
    if preserveBuffs then
        for effect in pairs(state) do
            if not Buffs.ByEffect[effect] then state[effect]=nil end
        end
    else
        table.clear(state)
    end
    if target.Parent then publish(target,state) end
    if next(state)==nil then release(target) end
end
function Effects.Apply(source: Model, target: Model, skill: any, refreshPurchasedBuff: boolean?): boolean
    if not alive(source) or not alive(target) then return false end
    if source ~= target and not Isolation.Allows(source,target) then return false end
    local effect = skill.effect
    if not names[effect] then return false end
    local targetPlayer = Players:GetPlayerFromCharacter(target)
    -- Gate only the application, never the existing lifetime or level-up.
    if targetPlayer and Buffs.ByEffect[effect] and not Buffs.Eligible(skill,target:GetAttribute("Level")) then return false end
    if (effect=="earth" or effect=="life" or effect=="wind") and not Players:GetPlayerFromCharacter(target)
        and target:GetAttribute("Game1MonsterRuntime") ~= true then return false end
    local periodic = effect == "poison" or effect == "bleed"
    local rate, tickDamage, tickCount = 0, 0, 0
    if periodic then
        local maximum = tonumber(target:GetAttribute("MaxHP"))
        local pct = skill.damagePct
        rate = skill.ticksPerSecond
        if not maximum or maximum <= 0 or maximum ~= maximum or maximum == math.huge
            or type(pct) ~= "number" or pct ~= pct or pct < .01 or pct > 100
            or type(rate) ~= "number" or rate ~= rate or rate < .05 or rate > 10
            or type(skill.duration) ~= "number" or skill.duration ~= skill.duration or skill.duration < .5 or skill.duration > 20 then return false end
        tickCount = math.floor(skill.duration*rate+1e-8)
        if tickCount < 1 then return false end
        tickDamage = maximum*pct/100
    end
    local state = active[target]
    if not state then
        state = {}; active[target]=state
        connections[target] = {
            target:GetAttributeChangedSignal("LifeState"):Connect(function()
                if not alive(target) then Effects.Clear(target) end
            end),
            target.Destroying:Connect(function() release(target) end),
        }
    end
    -- Only the server-validated shop may replace a live buff. Other casts
    -- retain their existing non-refresh policy. Replacing the entry cancels
    -- its old expiry callback by identity, rather than adding durations.
    local canRefresh = refreshPurchasedBuff == true and source == target
        and targetPlayer ~= nil and Buffs.ById[skill.id] == skill
    if state[effect] and not canRefresh then return false end
    local startedAt = Workspace:GetServerTimeNow()
    local entry = {id=skill.id,power=skill.power,name=skill.name,expiresAt=startedAt+skill.duration}; state[effect]=entry
    if effect == "stun" then
        target:SetAttribute("SkillStunEpoch", (tonumber(target:GetAttribute("SkillStunEpoch")) or 0)+1)
    end
    publish(target,state)
    local function expire()
        if active[target] ~= state or state[effect] ~= entry then return end
        state[effect]=nil
        if target.Parent then publish(target,state) end
        if next(state)==nil then release(target) end
    end
    if periodic then
        local function scheduleAt(deadline: number, callback: () -> ())
            task.delay(math.max(0,deadline-Workspace:GetServerTimeNow()),callback)
        end
        local function tick(index: number)
            if active[target] ~= state or state[effect] ~= entry then return end
            if not alive(target) then expire(); return end
            -- The applied effect owns its lifetime. Keep the original source for
            -- attribution/isolation, even when its model is dead or removed.
            -- Round cumulative damage to preserve fractional damage over time.
            -- One % of MaxHP 100 gives one HP per tick even at current HP 50.
            local amount=math.floor(index*tickDamage+0.5)-math.floor((index-1)*tickDamage+0.5)
            if amount>0 then Damage.Apply(source,target,amount,false,true) end
            if active[target] ~= state or state[effect] ~= entry then return end
            -- One outstanding timer, no per-frame loop or burst of overdue ticks.
            local nextIndex=math.max(index+1,math.floor((Workspace:GetServerTimeNow()-startedAt)*rate+1e-8)+1)
            if nextIndex <= tickCount then
                scheduleAt(startedAt+nextIndex/rate,function() tick(nextIndex) end)
            else
                scheduleAt(entry.expiresAt,expire)
            end
        end
        scheduleAt(startedAt+1/rate,function() tick(1) end)
    end
    -- Players already receive Life through CharacterRegenerationService.
    -- Monsters use the same healing authority and one cancellable tick loop.
    if effect == "life" and not Players:GetPlayerFromCharacter(target) then
        task.spawn(function()
            while active[target] == state and state[effect] == entry and alive(target) do
                task.wait(1)
                if active[target] ~= state or state[effect] ~= entry or not alive(target)
                    or Workspace:GetServerTimeNow() > entry.expiresAt then break end
                Healing.Restore(target,entry.power)
            end
        end)
    end
    if not periodic then task.delay(skill.duration+0.01,expire) end
    return true
end
function Effects.CanCast(source: Model): boolean
    return alive(source) and source:GetAttribute("SkillStunned") ~= true and source:GetAttribute("SkillSilenced") ~= true
end
function Effects.IsActive(target: Model, effect: string): boolean
    local state = active[target]
    return state ~= nil and state[effect] ~= nil
end
return table.freeze(Effects)
