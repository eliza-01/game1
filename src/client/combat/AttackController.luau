local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local CombatShared = Shared:WaitForChild("combat")
local CharacterConfig = require(CharacterShared:WaitForChild("CharacterConfig"))
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local PresentationPhase = require(CombatShared:WaitForChild("AttackPresentationPhase"))
local VisualAimPolicy = require(CombatShared:WaitForChild("VisualAimReplicationPolicy"))
local CharacterAttackHitEnd = require(CombatShared:WaitForChild("CharacterAttackHitEnd"))
local BowProjectileConfig = require(CombatShared:WaitForChild("BowProjectileConfig"))
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local RigidMount = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("rig"):WaitForChild("RigidEquipmentMount"))
local BowVisual = require(script.Parent:WaitForChild("BowShotVisualController"))
local PosePipeline = require(script.Parent.Parent:WaitForChild("character")
    :WaitForChild("animation"):WaitForChild("PlayerPosePipeline"))
local AttackController = {}
local started = false
local Targeting = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("MobileAutoAimTargeting"))
local automaticChanged = Instance.new("BindableEvent")
local repeatInput = require(script.Parent:WaitForChild("AttackRepeatInput")).New(function(enabled)
    if not enabled then Targeting.ClearAttackWitness() end
    automaticChanged:Fire(enabled)
end)
local nextRangeCheckAt = 0
local RANGE_CHECK_INTERVAL = 0.10
local attemptAttack: () -> () = function() end

function AttackController.SetAttackHeld(source: string, held: boolean)
    repeatInput.SetHeld(source, held)
end

function AttackController.SetAutomaticAttack(enabled: boolean)
    local character = Players.LocalPlayer.Character
    local accepted = enabled and character ~= nil and character:GetAttribute("LifeState") == "Alive"
        and character:GetAttribute("Swimming") ~= true
        and Targeting.HasAttackTarget(character)
    repeatInput.SetAutomatic(accepted == true)
    nextRangeCheckAt = os.clock() + RANGE_CHECK_INTERVAL
    return repeatInput.IsAutomatic()
end
function AttackController.AutomaticAttackChanged(callback)
    return automaticChanged.Event:Connect(callback)
end
local movementController: any = nil
local animationController: any = nil
local aimPoseController: any = nil
local attackSequence = 0
local activeMeleeAimId = 0
local bowCaptureSequence = 0
local bowPresentationUntil = 0
local bowPresentationCharacter: Model? = nil
local meleePresentationSequence = 0
local meleePresentationUntil = 0
local meleePresentationCharacter: Model? = nil
local meleeHitEndAt = 0
local nextMeleeAimAt = 0
-- Gameplay aim packets are bounded; visual camera tracking remains every frame.
local MELEE_AIM_SEND_INTERVAL = 0.10
local meleeAimRemote: RemoteEvent? = nil
local bowAimRemote: RemoteEvent? = nil


-- Only client camera AIM is shared for an optional headshot classification.
-- Never send a weapon mesh transform, collision box, reach or target list.
local function publishMeleeAim()
    if not meleeAimRemote or activeMeleeAimId <= 0 then return end
    local character = Players.LocalPlayer.Character
    if not character or character:GetAttribute("LifeState") ~= "Alive" then return end
    if not aimPoseController or not aimPoseController.GetAimRay then return end
    local origin, direction = aimPoseController.GetAimRay()
    if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" then return end
    meleeAimRemote:FireServer({
        clientAttackId = activeMeleeAimId,
        aimOrigin = origin,
        aimDirection = direction,
    })
end

local function finishPresentation(sequence: number)
    if sequence ~= attackSequence then
        return
    end
    if movementController then
        if movementController.EndAimFacingCompensation then
            movementController.EndAimFacingCompensation()
        end
        if movementController.UnlockFacing then
            movementController.UnlockFacing()
        end
        if movementController.EndAttackMovement then
            movementController.EndAttackMovement()
        end
    end
    PosePipeline.CancelAfterPose(AttackController)
    bowCaptureSequence = 0
    bowPresentationUntil = 0
    bowPresentationCharacter = nil
    meleePresentationSequence = 0
    meleePresentationUntil = 0
    meleePresentationCharacter = nil
    meleeHitEndAt = 0
    nextMeleeAimAt = 0
    if activeMeleeAimId == sequence then
        activeMeleeAimId = 0
    end
    if aimPoseController and aimPoseController.EndAttack then
        aimPoseController.EndAttack()
    end
end

function AttackController.CancelForBounce(clientAttackId: number)
    local id = math.floor(tonumber(clientAttackId) or 0)
    if id <= 0 or id ~= attackSequence then
        return false
    end
    if activeMeleeAimId == id then
        activeMeleeAimId = 0
    end
    finishPresentation(id)
    return true
end

function AttackController.Start(movement: any?, animation: any?, aimPose: any?)
    movementController = movement
    animationController = animation
    aimPoseController = aimPose
    if started then return end
    started = true
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes")
    local attack = remotes:WaitForChild("AttackIntent")
    meleeAimRemote = remotes:WaitForChild("MeleeAimUpdate") :: RemoteEvent
    bowAimRemote = remotes:WaitForChild("BowAimUpdate") :: RemoteEvent

    local visualAimRemote = remotes:WaitForChild(PresentationPhase.AimRemoteName) :: UnreliableRemoteEvent
    local visualAimState = {sequence = 0, sentAt = 0}
    RunService.RenderStepped:Connect(function(_deltaTime)
        -- Stop repeat intent, never cancel the in-flight attack or camera lock.
        if repeatInput.IsAutomatic() and os.clock() >= nextRangeCheckAt then
            nextRangeCheckAt = os.clock() + RANGE_CHECK_INTERVAL
            local c = Players.LocalPlayer.Character
            if not c or c:GetAttribute("LifeState") ~= "Alive" or c:GetAttribute("Swimming") == true or not Targeting.HasAttackTarget(c) then
                repeatInput.SetAutomatic(false)
            end
        end
        -- Both weapon types track the live camera through the COMPLETE clip.
        -- Bow still captures one authoritative Release snapshot; melee updates
        -- bounded camera AIM packets until HitEnd, never hitboxes or damage.
        local isBowPresentation = bowCaptureSequence > 0
        local sequence = if isBowPresentation then bowCaptureSequence else meleePresentationSequence
        if sequence <= 0 then
            if not repeatInput.IsActive() then return end
            local c = Players.LocalPlayer.Character
            if not c or c:GetAttribute("LifeState") ~= "Alive" or c:GetAttribute("Swimming") == true or UiInputGuard.IsWorldSuspended()
                or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
                repeatInput.Clear()
                return
            end
            if repeatInput.ShouldAttempt(os.clock(), false) then attemptAttack() end
            return
        end
        local expectedCharacter = if isBowPresentation then bowPresentationCharacter else meleePresentationCharacter
        local presentationUntil = if isBowPresentation then bowPresentationUntil else meleePresentationUntil
        local playerCharacter = Players.LocalPlayer.Character
        local now = os.clock()
        if playerCharacter ~= expectedCharacter
            or not playerCharacter or playerCharacter:GetAttribute("LifeState") ~= "Alive"
            or playerCharacter:GetAttribute("SkillStunned") == true
            or playerCharacter:GetAttribute("Swimming") == true
            or now > presentationUntil then
            finishPresentation(sequence)
            return
        end
        if not aimPoseController or not movementController then return end
        local origin, direction = aimPoseController.GetAimRay()
        if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3"
            or direction.Magnitude <= 1e-6 then return end
        local target = origin + direction.Unit * AttackConfig.MaxAimDistance
        aimPoseController.UpdateTarget(target, direction)
        local unit = direction.Unit
        if VisualAimPolicy.ShouldSend(visualAimState, sequence, now, AttackConfig.VisualAimSendInterval, origin, unit) then
            VisualAimPolicy.Record(visualAimState, sequence, now, origin, unit)
            visualAimRemote:FireServer(sequence, origin, unit)
        end
        local root = playerCharacter:FindFirstChild("RootCollider")
        if root and root:IsA("BasePart") then
            movementController.UpdateAimFacingCompensation(target - root.Position)
        end
        -- The server still resolves a SINGLE contact at authored HitEnd.
        -- Send only a recent heading, not a client-selected hit result.
        if not isBowPresentation and activeMeleeAimId == sequence
            and now <= meleeHitEndAt and now >= nextMeleeAimAt then
            publishMeleeAim()
            nextMeleeAimAt = now + MELEE_AIM_SEND_INTERVAL
        end
    end)
    attemptAttack = function()
        repeatInput.NoteAttempt(os.clock())
        if UiInputGuard.IsWorldSuspended() or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then return end
        local player = Players.LocalPlayer
        local character = player.Character
        if not character or tostring(character:GetAttribute("LifeState") or "Alive") ~= "Alive" then
            return
        end

        if character:GetAttribute("SkillStunned") == true or character:GetAttribute("Swimming") == true then return end
        if not animationController then return end
        local isBow = string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) == "bow"
        -- Bow facing starts with Draw, not with the late target snapshot.
        -- This ray is already used by AttackIntent: no additional world raycast
        -- or per-frame target tracking is needed before Release.
        local bowAimOrigin, bowAimDirection = nil, nil
        if isBow then
            if not aimPoseController or not aimPoseController.GetAimRay then return end
            bowAimOrigin, bowAimDirection = aimPoseController.GetAimRay()
            if typeof(bowAimOrigin) ~= "Vector3" or typeof(bowAimDirection) ~= "Vector3"
                or bowAimDirection.Magnitude <= 1e-6 then return end
        end
        -- Every attack begins from the actual reticle RAY, not a near hit point.
        -- This avoids turning the torso away when a close target crosses camera.
        local initialAimOrigin, initialAimDirection = bowAimOrigin, bowAimDirection
        if not isBow then
            if not aimPoseController or not aimPoseController.GetAimRay then return end
            initialAimOrigin, initialAimDirection = aimPoseController.GetAimRay()
            if typeof(initialAimOrigin) ~= "Vector3" or typeof(initialAimDirection) ~= "Vector3"
                or initialAimDirection.Magnitude <= 1e-6 then return end
        end

        -- PlayAction owns the complete attack interval. It returns nil while the
        -- previous attack animation is still inside its configured timeline, so
        -- repeated input can never cut an attack short.
        local action = animationController.PlayAction("attack")
        if not action then
            return
        end

        local release = isBow and action.timeline and action.timeline.events
            and action.timeline.events[BowProjectileConfig.ReleaseEvent] or nil
        local hitEndEvent = if isBow then nil else CharacterAttackHitEnd.Resolve(action.timeline)
        if (isBow and not release) or (not isBow and not hitEndEvent) then
            warn(("[game1][attack] missing %s event(s): %s"):format(
                if isBow then "Release" else "HitEnd", tostring(action.clipId)))
            return
        end

        attackSequence += 1
        local sequence = attackSequence
        local attackDuration = math.max(0.05, tonumber(action.durationSeconds) or 0.05)
        local damagePoseStart = math.clamp(if isBow then release.time else hitEndEvent.time, 0, attackDuration)

        local root = character:FindFirstChild("RootCollider")
        -- Face the reticle immediately for Bow and Melee alike. Bow uses its
        -- initial camera direction only to drive presentation; the authoritative
        -- target is still captured just once close to Release.
        local presentationTarget = initialAimOrigin + initialAimDirection.Unit * AttackConfig.MaxAimDistance
        if root and root:IsA("BasePart") then
            local direction = Vector3.new(presentationTarget.X - root.Position.X, 0,
                presentationTarget.Z - root.Position.Z)
            if direction.Magnitude > 0.001 then
                -- Facing is a gameplay interval, not a function of the FBX clip's
                -- individual playback multiplier.
                if isBow and movementController and movementController.BeginAimFacingCompensation then
                    -- Bow tracks the reticle while idle, moving and backpedalling.
                    -- Moving feet follow travel; only the spine follows the aim.
                    -- A planted root rotates by the residual outside torso yaw.
                    movementController.BeginAimFacingCompensation(
                        attackDuration, AttackConfig.TorsoYawLimit, true
                    )
                    movementController.UpdateAimFacingCompensation(direction.Unit)
                elseif not isBow and movementController then
                    -- During a sword swing the lower body stays on the same
                    -- travel-facing path as Bow. At rest only the residual yaw
                    -- beyond the upper-body allowance turns the physical root.
                    -- The server independently clamps the saved camera heading
                    -- before its one authoritative HitEnd contact query.
                    if movementController.BeginAimFacingCompensation then
                        movementController.BeginAimFacingCompensation(
                            attackDuration,
                            movementController.MeleeMaxResidualYaw(), true
                        )
                        movementController.UpdateAimFacingCompensation(direction.Unit)
                    else
                        movementController.LockFacing(direction.Unit, attackDuration)
                    end
                end
            end
        end
        if movementController and movementController.BeginAttackMovement then
            -- Every weapon may attack while moving. The equipped weapon type
            -- resolves an authored lower-body gait + RunSpeed fraction; no
            -- weapon-specific numbers live in this controller.
            movementController.BeginAttackMovement(character:GetAttribute("EquippedWeaponType"), attackDuration)
        end

        if aimPoseController then
            -- The same torso controller applies both weapon types. The bow's
            -- cosmetic target follows the camera; Capture never changes it.
            aimPoseController.BeginAttack(presentationTarget, attackDuration)
        end


        task.delay(if isBow then math.max(0, action.endsAt - os.clock()) else attackDuration, function()
            finishPresentation(sequence)
        end)

        -- The server schedules Release. The initial camera direction is only
        -- validated as an attack request; it is NOT a captured hit or target.
        if isBow then
            attack:FireServer({
                clipId = action.clipId,
                clientAttackId = sequence,
                aimOrigin = bowAimOrigin,
                aimDirection = bowAimDirection,
            })
            -- Sample after authored composition AND live torso aim, on the first
            -- pose frame at Release. No anticipation and no second frame loop.
            bowCaptureSequence = sequence
            bowPresentationUntil = action.endsAt
            bowPresentationCharacter = character
            local weaponId = character:GetAttribute("EquippedWeaponBalanceId")
            local stunEpoch = character:GetAttribute("SkillStunEpoch")
            PosePipeline.ScheduleAfterPose(AttackController, action.startedAt + damagePoseStart, function()
                if sequence ~= bowCaptureSequence or sequence ~= attackSequence or player.Character ~= character
                    or character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("SkillStunned") == true
                    or character:GetAttribute("SkillStunEpoch") ~= stunEpoch
                    or character:GetAttribute("EquippedWeaponType") ~= "bow"
                    or character:GetAttribute("EquippedWeaponBalanceId") ~= weaponId then return end
                local origin, direction = aimPoseController.GetAimRay()
                if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" or direction.Magnitude <= 1e-6 then return end
                local launchOrigin = RigidMount.GetBowReleaseOrigin(character)
                bowAimRemote:FireServer({
                    clientAttackId = sequence,
                    aimOrigin = origin,
                    aimDirection = direction,
                    launchOrigin = launchOrigin,
                })
                -- Prediction is cosmetic only; the server supplies all contact,
                -- damage, embedding and correction data on the existing channel.
                if launchOrigin then
                    local ok, err = pcall(BowVisual.Predict, character, sequence, launchOrigin, origin, direction)
                    if not ok then warn("[game1][bow] visual prediction failed: " .. tostring(err)) end
                end
            end)
            return
        end

        -- Visual tracking persists until the final attack frame. Gameplay
        -- updates are limited to the pre-HitEnd interval and rate capped.
        meleePresentationSequence = sequence
        meleePresentationUntil = os.clock() + attackDuration
        meleePresentationCharacter = character
        meleeHitEndAt = os.clock() + hitEndEvent.time
        nextMeleeAimAt = 0
        activeMeleeAimId = sequence
        local lead = math.min(AttackConfig.MeleeAimCaptureLeadSeconds, hitEndEvent.time * 0.5)
        task.delay(math.max(0, hitEndEvent.time - lead), function()
            if sequence ~= attackSequence or activeMeleeAimId ~= sequence
                or player.Character ~= character or character:GetAttribute("LifeState") ~= "Alive"
                or character:GetAttribute("SkillStunned") == true then return end
            publishMeleeAim()
            activeMeleeAimId = 0
        end)
        attack:FireServer({
            clipId = action.clipId,
            clientAttackId = sequence,
            aimOrigin = initialAimOrigin,
            aimDirection = initialAimDirection,
        })
    end

    AttackController.RequestAttack = attemptAttack
    UserInputService.InputBegan:Connect(function(input, processed)
        if input.UserInputType == CharacterConfig.InputBindings.AttackPrimary[1]
            and not UiInputGuard.BlocksWorldInput(input, processed)
            and not UiInputGuard.IsPointerOnWorldInteraction() then
            repeatInput.SetHeld("mouse", true)
            attemptAttack()
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == CharacterConfig.InputBindings.AttackPrimary[1] then
            repeatInput.SetHeld("mouse", false)
        end
    end)
    UserInputService.WindowFocusReleased:Connect(repeatInput.Clear)
    UserInputService.TextBoxFocused:Connect(repeatInput.Clear)
    GuiService.MenuOpened:Connect(repeatInput.Clear)
    Players.LocalPlayer.CharacterRemoving:Connect(repeatInput.Clear)
    Players.LocalPlayer:WaitForChild("PlayerGui"):GetAttributeChangedSignal("Game1CharacterSceneInputBlocked"):Connect(repeatInput.Clear)
    Players.LocalPlayer.PlayerGui:GetAttributeChangedSignal("Game1SettingsInputBlocked"):Connect(repeatInput.Clear)
    Players.LocalPlayer.PlayerGui:GetAttributeChangedSignal("Game1InventoryInputBlocked"):Connect(repeatInput.Clear)
end
return AttackController
