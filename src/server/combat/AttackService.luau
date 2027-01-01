local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local SwimmingContact = require(CharacterShared:WaitForChild("SurfaceSwimmingContact"))
local CombatShared = Shared:WaitForChild("combat")
local HeldEquipment = require(Shared:WaitForChild("weapon"):WaitForChild("HeldEquipmentPolicy"))
local Config = require(CombatShared:WaitForChild("AttackConfig"))
local AttackTimelineConfig = require(CombatShared:WaitForChild("AttackTimelineConfig"))
local GameplayFallback = require(CombatShared:WaitForChild("GameplayAttackFallback"))
local CharacterAttackHitEnd = require(CombatShared:WaitForChild("CharacterAttackHitEnd"))
local MeleeHitPlan = require(CombatShared:WaitForChild("MeleeHitPlan"))
local WeaponBounceConfig = require(CombatShared:WaitForChild("WeaponBounceConfig"))
local CharacterAnimationRegistry = require(CharacterShared:WaitForChild("CharacterAnimationRegistry"))
local VariantMerge = require(CharacterShared:WaitForChild("CharacterAnimationVariantMerge"))
local AttackAimGeometry = require(CombatShared:WaitForChild("AttackAimGeometry"))
local MeleeMovingFacing = require(CombatShared:WaitForChild("MeleeMovingFacing"))
local BowAimGeometry = require(CombatShared:WaitForChild("BowAimGeometry"))
local BowProjectileConfig = require(CombatShared:WaitForChild("BowProjectileConfig"))
local BowHitscanService = require(script.Parent:WaitForChild("BowHitscanService"))
local BowAmmo = require(script.Parent:WaitForChild("BowAmmoService"))
local ContactAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("CombatContactEvents"))
local MeleeEnvironmentContact = require(script.Parent:WaitForChild("MeleeEnvironmentContact"))
-- Sway is an optional presentation reaction; it cannot block authoritative hits.
local swayOk, swayModule = pcall(function()
    return require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LandscapeSwayService"))
end)
local LandscapeSwayService = if swayOk then swayModule else nil
local AttackDamageResolver = require(script.Parent:WaitForChild("AttackDamageResolver"))
local gatheringOk, gatheringModule = pcall(function()
    local folder = assert(script.Parent.Parent:FindFirstChild("gathering"), "Gathering folder missing")
    return require(assert(folder:FindFirstChild("GatheringService"), "GatheringService missing"))
end)
local GatheringService = if gatheringOk then gatheringModule else nil
if not gatheringOk then warn("[game1][gathering] combat integration unavailable: " .. tostring(gatheringModule)) end
local CombatFeedbackService = require(script.Parent:WaitForChild("CombatFeedbackService"))
local AttackFeedbackTargeting = require(script.Parent:WaitForChild("AttackFeedbackTargeting"))
local AttackSessionStore = require(script.Parent:WaitForChild("AttackSessionStore"))
local AttackPresentation = require(script.Parent:WaitForChild("AttackPresentationState"))
local HostilePursuitRegistry = require(script.Parent:WaitForChild("HostilePursuitRegistry"))
local WeaponBounceService = require(script.Parent:WaitForChild("WeaponBounceService"))


local Report = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayCombatReport"))
local AttackService = {}
local pendingBowReleases: { [Player]: any } = {}
local lastBowIntent: {[Model]: number} = setmetatable({}, {__mode = "k"}) :: any

local function rowsForEquippedAttack(character: Model): any
    local profileId = tostring(character:GetAttribute("AnimationProfileId") or character:GetAttribute("CharacterArchetype") or "")
    local profile = CharacterAnimationRegistry.profiles[profileId]
    if not profile then return nil end
    local shared = CharacterAnimationRegistry.shared and CharacterAnimationRegistry.shared[profile.family or ""]
    local weaponSet = tostring(character:GetAttribute("AnimationWeaponSet") or "")
    if weaponSet ~= "" and weaponSet ~= "base" and weaponSet ~= "unarmed" then
        local ownWeapon = profile.weapons and profile.weapons[weaponSet]
        local commonWeapon = shared and shared.weapons and shared.weapons[weaponSet]
        local rows = VariantMerge.Rows(ownWeapon and ownWeapon.attack, commonWeapon and commonWeapon.attack)
        if #rows > 0 then return rows end
        -- In particular, a bow may NEVER fire using the fallback hands clip.
        if weaponSet == "bow" or weaponSet == "dualswords" or (weaponSet == "2hs" and GameplayFallback.Allowed(character)) then return nil end
    end
    return VariantMerge.Rows(profile.base and profile.base.attack, shared and shared.base and shared.base.attack)
end

local function allowedAttackDescriptor(character: Model, clipId: string): any?
    if clipId == "" then
        return nil
    end
    for _, descriptor in ipairs(rowsForEquippedAttack(character) or {}) do
        if tostring(descriptor.clipId or "") == clipId then
            return descriptor
        end
    end
    return nil
end

-- Authored server-clock checkpoints; no active hit window.
-- Client-authored CFrame/Size of a weapon is never accepted or consulted.
local triggerWeaponBounce

local function applyMeleeArc(player: Player, character: Model, root: BasePart,
    serial: number, clientAttackId: number, clipId: string, elapsed: number, baseDamage: number?,
    finalDamageSlice: any?): boolean
    local session = AttackSessionStore.Get(player)
    if not session or session.serial ~= serial or session.character ~= character
        or session.clientAttackId ~= clientAttackId or session.environmentBlocked
        or player.Character ~= character or character:GetAttribute("LifeState") ~= "Alive" then return false end
    if SwimmingContact.IsSwimming(character) then return false end
    if string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) == "bow" then return false end
    local reach = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Config.Range, 1, Config.MaxAimDistance)
    local arcAngle = math.clamp(tonumber(character:GetAttribute("MeleeArcAngle")) or Config.MeleeDefaultArcAngle, 1, 360)
    local padding = Config.MeleeVerticalPadding
    local facing = MeleeMovingFacing.Resolve(root.CFrame.LookVector, session.attackFacingDirection)

    if LandscapeSwayService then LandscapeSwayService.MeleeArc(root, reach, arcAngle, facing) end
    -- When Bounce is disabled, skip its pre-damage rays and pursuit lookup.
    -- Gathering is independent of actor contacts; ordinary world audio is a miss fallback.
    local bounceEligible = WeaponBounceConfig.Enabled and character:GetAttribute("InCombat") ~= true
        and HostilePursuitRegistry.Count(character) == 0
    local audioContact
    local collectAudio = ContactAudio.HasWorld(session.weaponType)
    if bounceEligible then
        local contact, surface = MeleeEnvironmentContact.Query(root, reach, arcAngle, facing, collectAudio)
        audioContact = surface
        if contact and triggerWeaponBounce(player, character, serial, clientAttackId, clipId, elapsed, contact) then
            return true
        end
    end

    local hitCount, _, damaged = AttackDamageResolver.Apply({
        player=player, character=character, root=root, serial=serial,
        aimOrigin=session.lastAimOrigin,
        aimDirection=session.lastAimDirection, attackRange=reach,
        arcAngleDegrees=arcAngle, verticalPadding=padding,
        facingDirection=facing, baseDamage=baseDamage, weaponType=session.weaponType,
        finalDamageSlice=finalDamageSlice,
    })
    if damaged > 0 then AttackSessionStore.MarkDamage(player, character, serial) end
    -- Actor damage and gathering share the same authoritative arc but neither
    -- excludes the other. Only one resource receipt per attack session.
    if GatheringService and not session.gatheringContact and (session.weaponType == "axe" or session.weaponType == "")
        and GatheringService.TryHit(player, character, root, reach, arcAngle, padding, facing) then
        session.gatheringContact = true
        return false
    end
    -- Sound-only world contact on a missed actor arc. Reuse bounce rays when already sampled.
    if collectAudio and hitCount == 0 and not session.gatheringContact then
        if not bounceEligible then
            local contact, surface = MeleeEnvironmentContact.Query(root, reach, arcAngle, facing, true)
            audioContact = contact or surface
        end
        ContactAudio.World(audioContact, session.weaponType)
    end
    return false
end

local function scheduleMeleeArc(player: Player, character: Model, root: BasePart,
    serial: number, clientAttackId: number, clipId: string, hitEndEvent: any, baseDamage: number?, finalDamageSlice: any?)
    local started = os.clock()
    task.delay(hitEndEvent.time, function()
        local session = AttackSessionStore.Get(player)
        if not session or session.serial ~= serial or session.clientAttackId ~= clientAttackId
            or session.character ~= character or player.Character ~= character
            or not character.Parent or session.environmentBlocked
            or character:GetAttribute("LifeState") ~= "Alive"
            or session.stunEpoch ~= (tonumber(character:GetAttribute("SkillStunEpoch")) or 0) then return end
        local currentRoot = character:FindFirstChild("RootCollider")
        if not currentRoot or not currentRoot:IsA("BasePart") then return end
        if session.weaponType ~= tostring(character:GetAttribute("EquippedWeaponType") or "")
            or session.weaponId ~= tostring(character:GetAttribute("EquippedWeaponBalanceId") or "") then return end
        if not AttackSessionStore.MarkMeleeResolved(player, character, serial, clientAttackId, hitEndEvent.index, hitEndEvent.count) then return end
        -- One geometry sample per checkpoint, never per client message.
        local bounced = applyMeleeArc(player, character, currentRoot, serial, clientAttackId, clipId,
            math.max(0, os.clock() - started), baseDamage, finalDamageSlice)
        if not bounced and hitEndEvent.index == hitEndEvent.count then
            local completed = AttackSessionStore.Get(player)
            if completed and completed.serial == serial and not completed.damageDealt and not completed.gatheringContact then
                local range = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Config.Range,
                    1, Config.MaxAimDistance)
                local aimedState = AttackFeedbackTargeting.Evaluate(character, currentRoot,
                    completed.lastAimOrigin, completed.lastAimDirection, range)
                CombatFeedbackService.PublishAttackOutcome(character, aimedState, false)
                if Config.DebugLogs then
                    print(("[game1][attack] zero_damage player=%s serial=%d source=melee_arc HitEnd")
                        :format(player.Name, serial))
                end
            end
        end
    end)
end

local function clearAttackState(
    player: Player,
    character: Model,
    serial: number,
    clientAttackId: number
): boolean
    local active = AttackSessionStore.Get(player)
    -- Bounce can extend recovery beyond the original animation duration.
    -- An older completion timer must never shorten that server cooldown.
    if active and active.character == character and active.serial == serial
        and active.clientAttackId == clientAttackId and os.clock() + 0.002 < active.untilTime then
        task.delay(active.untilTime - os.clock(), function()
            clearAttackState(player, character, serial, clientAttackId)
        end)
        return false
    end
    local finished = AttackSessionStore.Finish(player, character, serial, clientAttackId)
    if not finished then
        return false
    end

    if character.Parent and tonumber(character:GetAttribute("AttackSerial")) == serial then
        AttackPresentation.Clear(character)
        character:SetAttribute("AttackEndsAt", nil)
        character:SetAttribute("AttackHitEndAt", nil)
        character:SetAttribute("AttackClipId", nil)
        character:SetAttribute("AttackReleaseAt", nil)
    end
    return true
end

local function clearAttackStateLater(
    player: Player,
    character: Model,
    serial: number,
    clientAttackId: number,
    durationSeconds: number
)
    task.delay(durationSeconds, function()
        clearAttackState(player, character, serial, clientAttackId)
    end)
end

triggerWeaponBounce = function(
    player: Player,
    character: Model,
    serial: number,
    clientAttackId: number,
    clipId: string,
    elapsed: number,
    contact: any
): boolean
    if not WeaponBounceConfig.Enabled or not AttackSessionStore.CanBounce(player, character, serial, clientAttackId) then
        return false
    end

    local reverseSeconds = math.max(0, elapsed) / math.max(0.1, WeaponBounceConfig.ReverseSpeedMultiplier)
    local recoverySeconds = math.max(
        WeaponBounceConfig.MinimumRecoverySeconds,
        reverseSeconds + WeaponBounceConfig.RecoverySeconds
    )
    local now = os.clock()
    if not AttackSessionStore.BlockForBounce(player, character, serial, clientAttackId, now + recoverySeconds) then
        return false
    end
    character:SetAttribute("AttackEndsAt", now + recoverySeconds)
    character:SetAttribute("AttackHitEndAt", nil)
    character:SetAttribute("LastAttackBounced", true)
    local active = AttackSessionStore.Get(player)
    if active then AttackPresentation.Bounce(character, active.presentation, WeaponBounceConfig.ReverseSpeedMultiplier, recoverySeconds) end

    ContactAudio.World(contact, active and active.weaponType or character:GetAttribute("EquippedWeaponType"))
    WeaponBounceService.Publish(player, {
        clientAttackId = clientAttackId,
        clipId = clipId,
        position = contact.position,
        normal = contact.normal,
        assetId = tostring(contact.definition and contact.definition.slug or ""),
        reverseSpeedMultiplier = WeaponBounceConfig.ReverseSpeedMultiplier,
    })

    if Config.DebugLogs then
        print(("[game1][attack] bounce player=%s asset=%s part=%s elapsed=%.3f serial=%d")
            :format(
                player.Name,
                tostring(contact.definition and contact.definition.slug or "unknown"),
                tostring(contact.part and contact.part:GetFullName() or "unknown"),
                elapsed,
                serial
            ))
    end

    clearAttackStateLater(player, character, serial, clientAttackId, recoverySeconds)
    return true
end

-- One Release request, never a pre-Release hit snapshot. The server owns
-- cadence; early network arrivals wait for the authored Release deadline.
local function validBowRelease(player: Player, pending: any): boolean
    local character = pending.character
    return character.Parent ~= nil and player.Character == character
        and character:GetAttribute("LifeState") == "Alive"
        and character:GetAttribute("AttackSerial") == pending.serial
        and character:GetAttribute("SkillStunned") ~= true
        and pending.stunEpoch == (tonumber(character:GetAttribute("SkillStunEpoch")) or 0)
        and character:GetAttribute("EquippedWeaponType") == "bow"
        and tostring(character:GetAttribute("EquippedWeaponBalanceId") or "") == pending.weaponId
        and character:GetAttribute("EquippedWeaponSlug") == pending.weaponSlug
        and character:GetAttribute("EquippedItemInstanceId") == pending.itemInstanceId
end

local function finishBowRelease(player: Player, pending: any): boolean
    if pendingBowReleases[player] ~= pending then return false end
    pendingBowReleases[player] = nil -- consume once, including rejected shots
    local character = pending.character
    local root = character:FindFirstChild("RootCollider")
    if not pending.sample or not validBowRelease(player, pending) or SwimmingContact.IsSwimming(character)
        or not root or not root:IsA("BasePart") then
        return false
    end
    local sample = pending.sample
    -- Keep the local nock offset, not a stale world-space position if the
    -- character moves during the small network-early hold.
    local launch = if sample.launchLocal then root.CFrame:PointToWorldSpace(sample.launchLocal) else nil
    local snapshot = BowHitscanService.Capture(character, sample.origin, sample.direction, launch)
    if not snapshot then return false end
    if RunService:IsStudio() and Config.DebugLogs then
        print(("[game1][bow] release player=%s id=%d capture=%s delay_ms=%.0f")
            :format(player.Name, pending.clientAttackId,
                if pending.captureReceivedAt > pending.releaseAt then "late" else "on_time",
                math.max(0, (pending.captureReceivedAt - pending.releaseAt) * 1000)))
    end
    local released, _, reason = BowHitscanService.Release(player, character, snapshot, pending.clientAttackId)
    if reason then CombatFeedbackService.PublishBowUnavailable(character, reason) end
    return released
end

local function updateBowAim(player: Player, payload: any)
    if type(payload) ~= "table" then return end
    local pending = pendingBowReleases[player]
    if not pending or pending.clientAttackId ~= math.floor(tonumber(payload.clientAttackId) or 0) then return end
    local now = os.clock()
    if pending.sample or now > pending.releaseAt + BowProjectileConfig.CaptureGraceSeconds then return end
    if now < pending.releaseAt - BowProjectileConfig.CaptureWindowSeconds then return end
    if not validBowRelease(player, pending) then return end
    local root = pending.character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then return end
    local origin, direction = BowAimGeometry.Validate(root, payload.aimOrigin, payload.aimDirection)
    if not origin or not direction then return end
    local launch = BowAimGeometry.ValidateLaunch(root, payload.launchOrigin)
    pending.sample = {origin = origin, direction = direction,
        launchLocal = if launch then root.CFrame:PointToObjectSpace(launch) else nil}
    pending.captureReceivedAt = now
    if now >= pending.releaseAt then
        finishBowRelease(player, pending)
    end
end

local function beginBowRelease(player: Player, character: Model, root: BasePart,
    clientAttackId: number, serial: number, timing: any, payload: any, startedAt: number): boolean
    local releaseEvent = timing.events and timing.events[BowProjectileConfig.ReleaseEvent]
    local releaseTime = releaseEvent and tonumber(releaseEvent.time)
    if not releaseTime or releaseTime < 0 or releaseTime > timing.duration then return false end
    local origin, direction = BowAimGeometry.Validate(root, payload.aimOrigin, payload.aimDirection)
    if not origin or not direction then return false end
    local pending = {
        character = character,
        serial = serial,
        stunEpoch = tonumber(character:GetAttribute("SkillStunEpoch")) or 0,
        weaponId = tostring(character:GetAttribute("EquippedWeaponBalanceId") or ""),
        weaponSlug = character:GetAttribute("EquippedWeaponSlug"),
        itemInstanceId = character:GetAttribute("EquippedItemInstanceId"),
        clientAttackId = clientAttackId,
        releaseAt = startedAt + releaseTime,
        sample = nil,
        captureReceivedAt = nil,
    }
    pendingBowReleases[player] = pending
    task.delay(math.max(0, pending.releaseAt - os.clock()), function()
        if pendingBowReleases[player] ~= pending then return end
        if pending.sample then
            finishBowRelease(player, pending)
            return
        end
        task.delay(math.max(0, pending.releaseAt + BowProjectileConfig.CaptureGraceSeconds - os.clock()), function()
            if pendingBowReleases[player] ~= pending then return end
            pendingBowReleases[player] = nil
            if RunService:IsStudio() and Config.DebugLogs then
                warn(("[game1][bow] capture_timeout player=%s id=%d; no projectile (no stale aim)")
                    :format(player.Name, clientAttackId))
            end
        end)
    end)
    return true
end

local function attack(player: Player, payload: any)
    if type(payload) ~= "table" then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=invalid_payload"):format(player.Name))
        end
        return
    end

    local clipId = tostring(payload.clipId or "")
    local clientAttackId = math.floor(tonumber(payload.clientAttackId) or 0)
    if clientAttackId <= 0 or clientAttackId ~= clientAttackId or clientAttackId >= 2 ^ 53 then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=missing_client_attack_id"):format(player.Name))
        end
        return
    end

    local character = player.Character
    local root = character and character:FindFirstChild("RootCollider")
    if not (character and root and root:IsA("BasePart")) or character:GetAttribute("LifeState") ~= "Alive" then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=character_not_ready"):format(player.Name))
        end
        return
    end

    if not HeldEquipment.CanAttack(character) or character:GetAttribute("SkillStunned") == true or SwimmingContact.IsSwimming(character) then return end
    local descriptor = allowedAttackDescriptor(character, clipId)
    local fallback = clipId == GameplayFallback.ClipId and GameplayFallback.Allowed(character)
        and character:GetAttribute("Game1GameplayTestOwner") == player.UserId
    if not descriptor and not fallback then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=invalid_clip clip=%s"):format(player.Name, clipId))
        end
        return
    end

    -- Server cadence is authoritative and does not depend on the submitted clip
    -- length or a per-clip animation scaling override.
    local timing = AttackTimelineConfig.ResolveCharacterRuntime(clipId, character:GetAttribute("AttackSpeed"))
    if fallback then timing = GameplayFallback.Resolve(character) end
    if not timing then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=missing_timeline clip=%s"):format(player.Name, clipId))
        end
        return
    end

    local isBow = string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) == "bow"
    local releaseEvent = if isBow then timing.events and timing.events[BowProjectileConfig.ReleaseEvent] else nil
    local hitEndEvent = if isBow then nil else CharacterAttackHitEnd.Resolve(timing)
    local isDual = character:GetAttribute("EquippedWeaponType") == "dualswords"
    local meleePlan = if isBow then nil else MeleeHitPlan.Resolve(timing, isDual)
    if (isBow and not releaseEvent) or (not isBow and (not hitEndEvent or not meleePlan)) then
        if Config.DebugLogs then
            print(("[game1][attack] reject player=%s reason=missing_character_damage_window clip=%s"):format(player.Name, clipId))
        end
        return
    end

    -- No bow is allowed to reuse melee attack windows or an unvalidated camera.
    if isBow then
        if tostring(character:GetAttribute("AnimationWeaponSet") or "") ~= "bow" then return end
        local origin, direction = BowAimGeometry.Validate(root, payload.aimOrigin, payload.aimDirection)
        if not origin or not direction then return end
    end

    local now = os.clock()
    if AttackSessionStore.IsCoolingDown(player, now) then
        return
    end
    if isBow then
        if clientAttackId <= (lastBowIntent[character] or 0) then return end
        local ready, reason = BowAmmo.Check(player, character)
        if not ready then
            CombatFeedbackService.PublishBowUnavailable(character, reason)
            return
        end
    end

    local attackDuration = timing.duration
    local serial = (tonumber(character:GetAttribute("AttackSerial")) or 0) + 1
    local session = AttackSessionStore.Begin(player, character, serial, clientAttackId, now + attackDuration)
    if not isBow then
        local origin, direction = AttackAimGeometry.Normalize(root.Position, payload.aimOrigin, payload.aimDirection)
        AttackSessionStore.SetAim(player, character, serial, clientAttackId, origin, direction)
    end
    Report.Attack(character, serial, clipId)
    character:SetAttribute("AttackSerial", serial)
    character:SetAttribute("AttackClipId", clipId)
    character:SetAttribute("AttackStartedAt", now)
    character:SetAttribute("AttackEndsAt", now + attackDuration)
    character:SetAttribute("AttackHitEndAt", if hitEndEvent then now + hitEndEvent.time else nil)
    character:SetAttribute("AttackReleaseAt", if releaseEvent then now + releaseEvent.time else nil)
    character:SetAttribute("LastAttackHitZone", nil)
    character:SetAttribute("LastAttackHeadshot", false)
    character:SetAttribute("LastAttackBounced", false)

    if not isBow then pendingBowReleases[player] = nil end
    if isBow then
        if not beginBowRelease(player, character, root, clientAttackId, serial, timing, payload, now) then
            clearAttackState(player, character, serial, clientAttackId)
            return
        end
        lastBowIntent[character] = clientAttackId
    end
    -- Only after all server validation, including bow release registration.
    if not fallback then
        local visualOrigin, visualDirection = AttackAimGeometry.Normalize(root.Position, payload.aimOrigin, payload.aimDirection)
        if visualOrigin and visualDirection then
            AttackPresentation.SetAim(character, visualOrigin, visualDirection)
        else
            character:SetAttribute(AttackPresentation.AimAttribute, nil)
        end
        session.visualAimUpdatedAt = now
        session.presentation = AttackPresentation.Begin(character, serial, descriptor, attackDuration)
    end
    -- One attack session and one cooldown for the entire damage budget.
    if meleePlan then
        local totalDamage = tonumber(character:GetAttribute("Damage")) or 0
        local criticalByTarget = if timing.splitFinalDamage then {} else nil
        for _, contact in ipairs(meleePlan) do
            local baseDamage = if criticalByTarget then totalDamage
                elseif isDual then MeleeHitPlan.Damage(totalDamage, contact.index, contact.count) else nil
            local finalDamageSlice = if criticalByTarget
                then {criticalByTarget=criticalByTarget, index=contact.index, count=contact.count,
                    distribute=MeleeHitPlan.Damage} else nil
            scheduleMeleeArc(player, character, root, serial, clientAttackId, clipId, contact, baseDamage, finalDamageSlice)
        end
    end
    clearAttackStateLater(player, character, serial, clientAttackId, attackDuration)
end

-- This event carries AIM ONLY for a headshot upgrade. Geometry and
-- damage timing are never sourced from client packets (M358).
local function updateMeleeAim(player: Player, payload: any)
    if type(payload) ~= "table" then return end
    local clientAttackId = math.floor(tonumber(payload.clientAttackId) or 0)
    local character = player.Character
    if not character or tostring(character:GetAttribute("EquippedWeaponType") or "") == "bow" then return end
    local root = character:FindFirstChild("RootCollider")
    local session = AttackSessionStore.Get(player)
    if not root or not root:IsA("BasePart") or not session
        or session.character ~= character or session.clientAttackId ~= clientAttackId
        or session.environmentBlocked or session.hitResolved
        or character:GetAttribute("LifeState") ~= "Alive" then return end
    local now = os.clock()
    if now > session.untilTime or now < session.untilTime - Config.MaxMeleeAimWindowSeconds then return end
    local origin, direction = AttackAimGeometry.Normalize(root.Position, payload.aimOrigin, payload.aimDirection)
    if origin and direction then
        AttackSessionStore.SetAim(player, character, session.serial, clientAttackId, origin, direction)
    end
end

-- Cosmetic-only live aim for remote viewers, including after HitEnd/Release.
-- A stale or rejected attack cannot publish a pose; no damage state is written.
local function updateVisualAim(player: Player, clientAttackId: any, aimOrigin: any, aimDirection: any)
    local session = AttackSessionStore.Get(player)
    local character = player.Character
    if not session or not character or session.character ~= character or not session.presentation
        or session.clientAttackId ~= clientAttackId or session.environmentBlocked
        or session.stunEpoch ~= (tonumber(character:GetAttribute("SkillStunEpoch")) or 0)
        or character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("SkillStunned") == true
        or session.weaponType ~= tostring(character:GetAttribute("EquippedWeaponType") or "")
        or session.weaponId ~= tostring(character:GetAttribute("EquippedWeaponBalanceId") or "") then return end
    local now = os.clock()
    if now >= session.untilTime or now - (session.visualAimUpdatedAt or 0) < Config.VisualAimMinServerInterval then return end
    session.visualAimUpdatedAt = now
    local root = character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then return end
    local origin, direction = AttackAimGeometry.Normalize(root.Position, aimOrigin, aimDirection)
    if origin and direction then AttackPresentation.SetAim(character, origin, direction) end
end

function AttackService.Start()
    BowAmmo.Start()
    local remotes = ReplicatedStorage:FindFirstChild("Game1Remotes") or Instance.new("Folder")
    remotes.Name = "Game1Remotes"
    remotes.Parent = ReplicatedStorage

    local event = remotes:FindFirstChild("AttackIntent") or Instance.new("RemoteEvent")
    event.Name = "AttackIntent"
    event.Parent = remotes
    event.OnServerEvent:Connect(attack)

    local aimMeleeEvent = remotes:FindFirstChild("MeleeAimUpdate") or Instance.new("RemoteEvent")
    aimMeleeEvent.Name = "MeleeAimUpdate"
    aimMeleeEvent.Parent = remotes
    aimMeleeEvent.OnServerEvent:Connect(updateMeleeAim)

    local aimEvent = remotes:FindFirstChild("BowAimUpdate") or Instance.new("RemoteEvent")
    aimEvent.Name = "BowAimUpdate"
    aimEvent.Parent = remotes
    aimEvent.OnServerEvent:Connect(updateBowAim)

    local visualAim = remotes:FindFirstChild(AttackPresentation.AimRemoteName) or Instance.new("UnreliableRemoteEvent")
    visualAim.Name = AttackPresentation.AimRemoteName
    visualAim.Parent = remotes
    visualAim.OnServerEvent:Connect(updateVisualAim)

    Players.PlayerRemoving:Connect(AttackSessionStore.Forget)
    Players.PlayerRemoving:Connect(function(player)
        pendingBowReleases[player] = nil
    end)
end

return table.freeze(AttackService)
