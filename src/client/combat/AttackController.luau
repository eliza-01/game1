local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local CombatShared = Shared:WaitForChild("combat")
local HeldEquipment = require(Shared:WaitForChild("weapon"):WaitForChild("HeldEquipmentPolicy"))
local CharacterConfig = require(CharacterShared:WaitForChild("CharacterConfig"))
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local PresentationPhase = require(CombatShared:WaitForChild("AttackPresentationPhase"))
local VisualAimPolicy = require(CombatShared:WaitForChild("VisualAimReplicationPolicy"))
local CharacterAttackHitEnd = require(CombatShared:WaitForChild("CharacterAttackHitEnd"))
local BowProjectileConfig = require(CombatShared:WaitForChild("BowProjectileConfig"))
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local NpcModal = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcModal"))
local RigidMount = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("rig"):WaitForChild("RigidEquipmentMount"))
local BowAmmo = require(script.Parent:WaitForChild("BowAmmoClient"))
local PosePipeline = require(script.Parent.Parent:WaitForChild("character")
    :WaitForChild("animation"):WaitForChild("PlayerPosePipeline"))
local AttackController = {}
local started = false
local Targeting = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("MobileAutoAimTargeting"))
local automaticChanged = Instance.new("BindableEvent")
local movementController: any = nil
local cameraController: any = nil
local approach = require(script.Parent:WaitForChild("AutomaticAttackApproach")).New()
local function clearApproach()
    approach.Clear()
    if movementController then
        movementController.SetAutomaticDirection(nil)
        movementController.SetAutomaticFacing(nil)
    end
end
local repeatInput = require(script.Parent:WaitForChild("AttackRepeatInput")).New(function(enabled)
    if not enabled then clearApproach() end
    automaticChanged:Fire(enabled)
end)
local attemptAttack: (boolean?) -> () = function() end

function AttackController.SetAttackHeld(source: string, held: boolean)
    repeatInput.SetHeld(source, held and HeldEquipment.CanAttack(Players.LocalPlayer.Character))
end

local function blockedByAmmo(character: Model): boolean
    local reason = BowAmmo.BlockReason(Players.LocalPlayer, character)
    if not reason then return false end
    repeatInput.Clear()
    BowAmmo.Notice(reason)
    return true
end

function AttackController.SetAutomaticAttack(enabled: boolean)
    local character = Players.LocalPlayer.Character
    local accepted = enabled and HeldEquipment.CanAttack(character) and character:GetAttribute("LifeState") == "Alive"
        and character:GetAttribute("Swimming") ~= true and not blockedByAmmo(character)
        and cameraController and Targeting.AttackAnchor(character, cameraController.AutoAimTarget()) ~= nil
    repeatInput.SetAutomatic(accepted == true)
    return repeatInput.IsAutomatic()
end
function AttackController.AutomaticAttackChanged(callback)
    return automaticChanged.Event:Connect(callback)
end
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
local attackTarget: Model? = nil
local lastTargetPoint: Vector3? = nil
-- Gameplay aim packets are bounded; attack presentation tracks its own ray.
local MELEE_AIM_SEND_INTERVAL = 0.10
local meleeAimRemote: RemoteEvent? = nil
local bowAimRemote: RemoteEvent? = nil


-- Automatic attacks use the locked body. Manual attacks use the unchanged reticle.
local function targetRay(character: Model, point: Vector3, launch: Vector3?): (Vector3?, Vector3?)
    local root = character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then return nil, nil end
    local origin = launch or Targeting.Origin(root)
    local delta = point - origin
    if delta.Magnitude <= 1e-6 then return nil, nil end
    return origin, delta.Unit
end

local function activeAim(character: Model, launch: Vector3?): (Vector3?, Vector3?)
    if attackTarget then
        local targetRoot = Targeting.AttackAnchor(character, attackTarget)
        if targetRoot then lastTargetPoint = targetRoot.Position end
        if lastTargetPoint then return targetRay(character, lastTargetPoint, launch) end
        return nil, nil
    end
    return aimPoseController.GetAimRay()
end

-- Only an aim ray is shared for an optional headshot classification.
-- Never send a weapon mesh transform, collision box, reach or target list.
local function publishMeleeAim()
    if not meleeAimRemote or activeMeleeAimId <= 0 then return end
    local character = Players.LocalPlayer.Character
    if not character or character:GetAttribute("LifeState") ~= "Alive" then return end
    if not aimPoseController or not aimPoseController.GetAimRay then return end
    local origin, direction = activeAim(character)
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
    attackTarget, lastTargetPoint = nil, nil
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

local function updateAutomatic(character, now, busy): boolean
    if not repeatInput.IsAutomatic() then return false end
    if not character or not character.Parent or character:GetAttribute("LifeState") ~= "Alive"
        or character:GetAttribute("Swimming") == true or UiInputGuard.IsWorldSuspended() or NpcModal.IsOpen()
        or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() ~= nil then
        repeatInput.SetAutomatic(false)
        return false
    end
    if busy or repeatInput.HasHeld() or character:GetAttribute("SkillStunned") == true or not movementController.CanAutomaticAttack() then
        clearApproach()
        return false
    end
    if blockedByAmmo(character) then return false end
    local target, point = cameraController.AutoAimFocus()
    local targetRoot = Targeting.AttackAnchor(character,target)
    local root = character:FindFirstChild("RootCollider")
    if not targetRoot or not point or not root or not root:IsA("BasePart") then
        -- A dying target may be replaced by the camera this frame. It cannot
        -- move/attack us before that; a cleared lock turns the mode off.
        clearApproach()
        return false
    end
    local direction, ready = approach.Update(now,character,target,root,targetRoot,point,
        movementController.CanAutomaticTravel())
    movementController.SetAutomaticDirection(direction)
    if not ready then movementController.SetAutomaticFacing(nil); return false end
    local offset = point - root.Position
    local flat = Vector3.new(offset.X, 0, offset.Z)
    local forward = root.CFrame.LookVector
    local flatForward = Vector3.new(forward.X, 0, forward.Z)
    local mayTurn = movementController.CanAutomaticTravel()
    movementController.SetAutomaticFacing(if ready and mayTurn then flat else nil)
    if ready and flat.Magnitude > .001 and flatForward.Magnitude > .001 then
        local limit = if mayTurn then AttackConfig.TorsoYawLimit else AttackConfig.MovingTorsoYawLimit
        if flat.Unit:Dot(flatForward.Unit) < math.cos(limit) then return false end
    end
    return ready
end

function AttackController.Start(movement: any?, animation: any?, aimPose: any?, camera: any?)
    movementController = movement
    cameraController = camera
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
    if cameraController then
        cameraController.AutoAimChanged(function(target)
            clearApproach()
            if not target then repeatInput.SetAutomatic(false) end
        end)
    end
    NpcModal.OnChanged(function()
        if NpcModal.IsOpen() then repeatInput.SetAutomatic(false) end
    end)
    RunService.RenderStepped:Connect(function(_deltaTime)
        -- Both weapon types track their pinned aim source through the COMPLETE clip.
        -- Bow still captures one authoritative Release snapshot; melee updates
        -- bounded AIM packets until HitEnd, never hitboxes or damage.
        local isBowPresentation = bowCaptureSequence > 0
        local sequence = if isBowPresentation then bowCaptureSequence else meleePresentationSequence
        local now = os.clock()
        local actor = Players.LocalPlayer.Character
        if (sequence > 0 or repeatInput.IsActive()) and actor and not HeldEquipment.CanAttack(actor) then
            if repeatInput.IsActive() then repeatInput.Clear() end
            if sequence > 0 then finishPresentation(sequence) end
            return
        end
        local automaticReady = updateAutomatic(actor, now, sequence > 0)
        if sequence <= 0 then
            if not repeatInput.IsActive() then return end
            local c = Players.LocalPlayer.Character
            if not c or c:GetAttribute("LifeState") ~= "Alive" or c:GetAttribute("Swimming") == true or UiInputGuard.IsWorldSuspended()
                or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
                repeatInput.Clear()
                return
            end
            if repeatInput.ShouldAttempt(now, false, automaticReady) then attemptAttack(not repeatInput.HasHeld()) end
            return
        end
        local expectedCharacter = if isBowPresentation then bowPresentationCharacter else meleePresentationCharacter
        local presentationUntil = if isBowPresentation then bowPresentationUntil else meleePresentationUntil
        local playerCharacter = Players.LocalPlayer.Character
        if playerCharacter ~= expectedCharacter
            or not playerCharacter or playerCharacter:GetAttribute("LifeState") ~= "Alive"
            or playerCharacter:GetAttribute("SkillStunned") == true
            or playerCharacter:GetAttribute("Swimming") == true
            or now > presentationUntil then
            finishPresentation(sequence)
            return
        end
        if not aimPoseController or not movementController then return end
        local origin, direction = activeAim(playerCharacter)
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
    attemptAttack = function(automatic: boolean?)
        repeatInput.NoteAttempt(os.clock())
        if UiInputGuard.IsWorldSuspended() or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then return end
        local player = Players.LocalPlayer
        local character = player.Character
        if not character or tostring(character:GetAttribute("LifeState") or "Alive") ~= "Alive" then
            return
        end

        if not HeldEquipment.CanAttack(character) then repeatInput.Clear(); return end
        if character:GetAttribute("SkillStunned") == true or character:GetAttribute("Swimming") == true then return end
        if not animationController or blockedByAmmo(character) then return end
        local isBow = string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) == "bow"
        local selected, selectedPoint = nil, nil
        if automatic then
            selected, selectedPoint = cameraController.AutoAimFocus()
            if not selectedPoint or not Targeting.AttackAnchor(character, selected) then return end
        end
        -- Bow facing starts with Draw, not with the late target snapshot.
        -- This ray is already used by AttackIntent: no additional world raycast
        -- or per-frame target tracking is needed before Release.
        local bowAimOrigin, bowAimDirection = nil, nil
        if isBow then
            if not aimPoseController or not aimPoseController.GetAimRay then return end
            if selectedPoint then bowAimOrigin, bowAimDirection = targetRay(character, selectedPoint)
            else bowAimOrigin, bowAimDirection = aimPoseController.GetAimRay() end
            if typeof(bowAimOrigin) ~= "Vector3" or typeof(bowAimDirection) ~= "Vector3"
                or bowAimDirection.Magnitude <= 1e-6 then return end
        end
        -- Every attack begins from its actual aim RAY, not a near camera hit point.
        -- This avoids turning the torso away when a close target crosses camera.
        local initialAimOrigin, initialAimDirection = bowAimOrigin, bowAimDirection
        if not isBow then
            if not aimPoseController or not aimPoseController.GetAimRay then return end
            if selectedPoint then initialAimOrigin, initialAimDirection = targetRay(character, selectedPoint)
            else initialAimOrigin, initialAimDirection = aimPoseController.GetAimRay() end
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

        if repeatInput.IsAutomatic() then clearApproach() end
        attackSequence += 1
        attackTarget, lastTargetPoint = selected, selectedPoint
        local sequence = attackSequence
        local attackDuration = math.max(0.05, tonumber(action.durationSeconds) or 0.05)
        local damagePoseStart = math.clamp(if isBow then release.time else hitEndEvent.time, 0, attackDuration)

        local root = character:FindFirstChild("RootCollider")
        -- Face the chosen aim immediately for Bow and Melee alike. Bow uses its
        -- initial aim direction only to drive presentation; the authoritative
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
            -- cosmetic target follows the attack ray; Capture never changes it.
            aimPoseController.BeginAttack(presentationTarget, attackDuration, initialAimDirection)
        end


        task.delay(if isBow then math.max(0, action.endsAt - os.clock()) else attackDuration, function()
            finishPresentation(sequence)
        end)

        -- The server schedules Release. The initial aim direction is only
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
                local launchOrigin = RigidMount.GetBowReleaseOrigin(character)
                local origin, direction = activeAim(character, launchOrigin)
                if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" or direction.Magnitude <= 1e-6 then return end
                bowAimRemote:FireServer({
                    clientAttackId = sequence,
                    aimOrigin = origin,
                    aimDirection = direction,
                    launchOrigin = launchOrigin,
                })
                -- Only the server can launch a projectile, after the debit.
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

    AttackController.RequestAttack = function() attemptAttack(false) end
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
