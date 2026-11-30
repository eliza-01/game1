-- NPC presentation state machine. Combat AI owns decisions; this module owns tracks.
-- Equipment remains attached in every state. Only an authored idle_special with
-- disarm=true may request a temporary weapon-visibility override.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local DeathAnimationPolicy = require(Shared:WaitForChild("combat"):WaitForChild("DeathAnimationPolicy"))
local NpcMovementPolicy = require(Shared:WaitForChild("npc"):WaitForChild("NpcMovementPolicy"))
local AnimationSpeedScaling = require(Shared:WaitForChild("animation"):WaitForChild("AnimationSpeedScaling"))
local WeaponPresentationState = require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponPresentationState"))
local NpcIdlePresentation = require(script.Parent:WaitForChild("NpcIdlePresentation"))
local NpcLocomotionPresentation = require(script.Parent:WaitForChild("NpcLocomotionPresentation"))
local Tracks = require(script.Parent:WaitForChild("NpcAnimationTracks"))

local NpcAnimationService = {}

function NpcAnimationService.Create(entity: Model, visual: Model, profile: any?): any
    local controller = visual:FindFirstChildOfClass("AnimationController")
        or visual:FindFirstChildWhichIsA("AnimationController", true)
    if not controller then
        controller = Instance.new("AnimationController")
        controller.Name = "AnimationController"
        controller.Parent = visual
    end
    for _, child in ipairs(entity:GetDescendants()) do
        if child:IsA("AnimationController") and child ~= controller then child:Destroy() end
    end
    local animator = controller:FindFirstChildOfClass("Animator")
    if not animator then
        animator = Instance.new("Animator")
        animator.Parent = controller
    end

    local weaponSet = tostring(entity:GetAttribute("NpcWeaponSet") or "unarmed")
    local function first(slot: string): any?
        return Tracks.PublishedRows(profile, slot, weaponSet)[1]
    end
    local weaponPresentation = WeaponPresentationState.new(entity)
    local idle = NpcIdlePresentation.new(entity, animator, profile, weaponSet, weaponPresentation)
    local combatIdle = Tracks.Load(animator, first("combat_idle") or first("idle"), true)
    local locomotion = NpcLocomotionPresentation.new(entity, animator, profile, weaponSet)
    local deathClip = Tracks.Load(animator, first("death"), false)
    local death = deathClip and deathClip.track or nil
    local attackClips: {[string]: any} = {}
    local dying, finished, disposed = false, false, false
    local attacking, moving, returning, returnMoving = false, false, false, false
    local combatActive = false
    local deathStartedAt = 0

    for _, row in ipairs(Tracks.PublishedRows(profile, "attack", weaponSet)) do
        local clip = Tracks.Load(animator, row, false)
        if clip then attackClips[tostring(row.clipId or row.animationId)] = clip end
    end
    local currentAttack: any? = nil

    local function stopCombatTracks()
        Tracks.Stop(combatIdle)
        locomotion:Stop()
    end

    local function syncState()
        if dying or disposed then return end
        if returning then
            -- ReturnWait is passive (no target): play ordinary idle, never
            -- combat_idle or idle_special until the authored home pose is restored.
            Tracks.Stop(combatIdle)
            if returnMoving then
                idle:Stop()
                locomotion:Play(NpcMovementPolicy.ModeFor("Peace"))
            else
                locomotion:Stop()
                idle:Start(false)
            end
        elseif combatActive then
            idle:Stop()
            if attacking then return end
            if moving then
                Tracks.Stop(combatIdle)
                locomotion:Play(NpcMovementPolicy.ModeFor("Combat"))
            else
                locomotion:Stop()
                entity:SetAttribute("NpcAnimationState", "combat_idle")
                Tracks.Play(entity, combatIdle, "combat_idle")
            end
        else
            attacking = false
            moving = false
            Tracks.Stop(currentAttack)
            currentAttack = nil
            stopCombatTracks()
            idle:Start(true)
        end
    end

    local function setCombatActive(value: boolean)
        if dying or disposed or combatActive == value then return end
        combatActive = value
        syncState()
    end

    local function setCombatMoving(value: boolean)
        if dying or disposed then return end
        if moving == value then return end
        moving = value
        syncState()
    end

    local function setReturnActive(value: boolean)
        if dying or disposed or returning == value then return end
        returning = value
        if not returning then returnMoving = false end
        syncState()
    end

    local function setReturnMoving(value: boolean)
        if dying or disposed or returnMoving == value then return end
        returnMoving = value
        syncState()
    end

    local function startAttack(row: any?, speedPercent: number?): (boolean, AnimationTrack?)
        if dying or disposed then return false, nil end
        -- The action state is valid even if no optional attack animation was published.
        attacking = true
        idle:Stop()
        stopCombatTracks()
        Tracks.Stop(currentAttack)
        currentAttack = row and attackClips[tostring(row.clipId or row.animationId)] or nil
        entity:SetAttribute("NpcAnimationState", "attack")
        if currentAttack then
            currentAttack.track.Looped = false
            Tracks.Play(entity, currentAttack, "attack", 0.05, speedPercent)
        end
        -- The owning AI schedules Hit and completion; expose the SAME loaded
        -- track so fallback timing follows the actual published clip length.
        return true, if currentAttack then currentAttack.track else nil
    end

    local function attackLength(row)
        local clip = row and attackClips[tostring(row.clipId or row.animationId)]
        return clip and clip.track.Length or nil
    end

    local function endAttack()
        if not attacking then return end
        attacking = false
        Tracks.Stop(currentAttack)
        currentAttack = nil
        syncState()
    end

    local function beginDeath()
        if dying or disposed then return end
        dying = true
        deathStartedAt = os.clock()
        attacking = false
        -- Do not disarm, detach or drop equipment at death.
        entity:SetAttribute("NpcAnimationState", "death")
        entity:SetAttribute("DeathAnimationStartedAt", deathStartedAt)
        entity:SetAttribute("DeathTerminalPoseHeld", false)
        entity:SetAttribute("DeathAnimationAssetId", deathClip and deathClip.row.animationId or nil)
        if death then DeathAnimationPolicy.Start(death, AnimationSpeedScaling.ResolveForAnimation(entity, "death", deathClip and deathClip.row and deathClip.row.animationId) / 100) end
        idle:Stop()
        stopCombatTracks()
        Tracks.Stop(currentAttack)
        currentAttack = nil
    end

    local function step(delta: number): boolean
        if disposed then return false end
        if not dying then
            idle:Step(delta)
            return false
        end
        if finished then return false end
        if not death then
            finished = true
            return true
        end
        local reached, terminalTime = DeathAnimationPolicy.LatchVisibleTerminalPose(death, delta)
        if not reached and death.Length <= 0 and os.clock() - deathStartedAt >= 8 then
            warn("[game1][npc] unresolved death animation; releasing corpse lifecycle: " .. entity.Name)
            finished = true
            return true
        end
        if reached then
            finished = true
            entity:SetAttribute("DeathAnimationLength", death.Length)
            entity:SetAttribute("DeathAnimationTerminalTime", terminalTime)
            entity:SetAttribute("DeathTerminalPoseHeld", true)
            entity:SetAttribute("DeathTerminalPoseHeldAt", os.clock())
            if RunService:IsStudio() then
                local root = entity:FindFirstChild("HumanoidRootPart")
                print(string.format("[M701][npc-death] HELD %s · asset=%s · %.3f/%.3f · speed=%.3f · playing=%s · anchored=%s",
                    tostring(entity:GetAttribute("NpcSlug")), tostring(deathClip.row.animationId), terminalTime, death.Length,
                    death.Speed, tostring(death.IsPlaying), tostring(root and root.Anchored)))
            end
            return true
        end
        return false
    end

    local changedRun = entity:GetAttributeChangedSignal("RunSpeed"):Connect(function()
        if not attacking then syncState() end
    end)
    local changedAttack = entity:GetAttributeChangedSignal("AttackSpeed"):Connect(function()
        if not attacking then syncState() end
    end)
    local function destroy()
        if disposed then return end
        disposed = true
        changedRun:Disconnect()
        changedAttack:Disconnect()
        idle:Destroy()
        weaponPresentation:Destroy()
        stopCombatTracks()
        locomotion:Destroy()
        Tracks.Stop(currentAttack)
        Tracks.Stop(deathClip)
        for _, clip in pairs(attackClips) do Tracks.Stop(clip) end
    end
    syncState()
    return {
        BeginDeath = beginDeath, Step = step, Destroy = destroy,
        SetCombatActive = setCombatActive, SetCombatMoving = setCombatMoving,
        SetReturnActive = setReturnActive, SetReturnMoving = setReturnMoving,
        StartAttack = startAttack, AttackLength = attackLength, EndAttack = endAttack,
    }
end

return table.freeze(NpcAnimationService)
