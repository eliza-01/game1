-- Roblox Studio: StarterPlayer.StarterPlayerScripts.Game1Client.MovementController (ModuleScript)
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local Workspace = game:GetService("Workspace")

local Game1Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Game1Shared:WaitForChild("character")
local WeaponShared = Game1Shared:WaitForChild("weapon")
local CharacterConfig = require(CharacterShared:WaitForChild("CharacterConfig"))
local CharacterMovementConfig = require(CharacterShared:WaitForChild("CharacterMovementConfig"))
local WeaponAttackMovement = require(WeaponShared:WaitForChild("WeaponAttackMovement"))
local CombatShared = Game1Shared:WaitForChild("combat")
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local MeleeFacingPolicy = require(CombatShared:WaitForChild("MeleeFacingPolicy"))
local GameOptions = require(Game1Shared:WaitForChild("GameOptions"))
local JumpSettings = GameOptions.PlayerJumpSettings()
local SwimSettings = GameOptions.PlayerSwimmingSettings()
local SwimPolicy = require(CharacterShared:WaitForChild("SurfaceSwimmingPolicy"))

local Swim = require(script.Parent:WaitForChild("SurfaceSwimmingController"))
local MonsterContact = require(script.Parent:WaitForChild("MonsterMovementContact"))
local MovementController = {}

local localPlayer = Players.LocalPlayer
local started = false
local keysDown: { [Enum.KeyCode]: boolean } = {}
local touchAxis = Vector2.zero
local touchMovementActive = false
local automaticDirection: Vector3? = nil
local automaticFacing: Vector3? = nil
local jumpRequested = false
local touchJumpHeld = false
local jumpInFlight = false
local fallForce: VectorForce? = nil
local fallAttachment: Attachment? = nil
local airLockUntil = 0
local facingLockDirection: Vector3? = nil
local facingLockUntil = 0
local aimFacingActive = false
local aimFacingLive = false
local aimFacingStartedAt = 0
local aimFacingEndsAt = 0
local aimFacingStartDirection: Vector3? = nil
local aimFacingTargetDirection: Vector3? = nil
local aimFacingMaxResidualYaw = 0
local meleeMaxResidualYaw = MeleeFacingPolicy.MaxResidualYaw(nil)
local meleeArcConnection: RBXScriptConnection? = nil
local movementLockUntil = 0
local socialMovementLocked = false
local movementMode = "Run"
local movementDirectionMode = "Forward"
local forcedWalk = false
local attackMovementActive = false
local attackMovementEndsAt = 0
local attackMovementMode = "Run"
local attackMovementRunSpeedMultiplier = 1

local character: Model? = nil
local root: BasePart? = nil
local navigationRoot: BasePart? = nil
local controllerManager: ControllerManager? = nil
local groundController: GroundController? = nil
local airController: AirController? = nil
local groundSensor: ControllerPartSensor? = nil

local function clearCharacter()
    Swim.Reset()
    touchJumpHeld = false
	if meleeArcConnection then meleeArcConnection:Disconnect(); meleeArcConnection = nil end
	meleeMaxResidualYaw = MeleeFacingPolicy.MaxResidualYaw(nil)
    table.clear(keysDown)
    touchAxis = Vector2.zero
    touchMovementActive = false
    automaticDirection = nil
    automaticFacing = nil
    if fallForce then fallForce:Destroy(); fallForce = nil end
    if fallAttachment then fallAttachment:Destroy(); fallAttachment = nil end
    jumpInFlight = false
	character = nil
	root = nil
	navigationRoot = nil
	controllerManager = nil
	groundController = nil
	airController = nil
	groundSensor = nil
	jumpRequested = false
	airLockUntil = 0
	facingLockDirection = nil
	facingLockUntil = 0
	aimFacingActive = false
	aimFacingLive = false
	aimFacingStartedAt = 0
	aimFacingEndsAt = 0
	aimFacingStartDirection = nil
	aimFacingTargetDirection = nil
	aimFacingMaxResidualYaw = 0
	movementLockUntil = 0
    socialMovementLocked = false
	movementMode = "Run"
	movementDirectionMode = "Forward"
	forcedWalk = false
	attackMovementActive = false
	attackMovementEndsAt = 0
	attackMovementMode = "Run"
	attackMovementRunSpeedMultiplier = 1
end

local function attackMovementRunning(now: number?): boolean
	if not attackMovementActive then
		return false
	end
	if (now or os.clock()) >= attackMovementEndsAt then
		attackMovementActive = false
		attackMovementEndsAt = 0
		if character then
			character:SetAttribute("AttackMovementActive", false)
		end
		return false
	end
	return true
end

local function baseMoveSpeedForCurrentState(targetCharacter: Model): number
	if attackMovementRunning() then
		local speed = CharacterMovementConfig.RobloxSpeedAtRunMultiplier(
			targetCharacter:GetAttribute("CharacterArchetype"),
			targetCharacter:GetAttribute("RunSpeed"),
			attackMovementRunSpeedMultiplier
		)
		if movementMode == "Walk" then
			return math.min(speed, CharacterMovementConfig.RobloxSpeed(
				targetCharacter:GetAttribute("CharacterArchetype"),
				targetCharacter:GetAttribute("RunSpeed"), "Walk"))
		end
		return speed
	end
	return CharacterMovementConfig.RobloxSpeed(
		targetCharacter:GetAttribute("CharacterArchetype"),
		targetCharacter:GetAttribute("RunSpeed"),
		movementMode
	)
end

local function bindCharacter(newCharacter: Model)
	clearCharacter()

	local newRoot = newCharacter:WaitForChild("RootCollider", 10)
	local newNavigationRoot = newCharacter:WaitForChild("NavigationRoot", 10)
	local newManager = newCharacter:WaitForChild("ControllerManager", 10)
	if not newRoot or not newRoot:IsA("BasePart") then
		warn("[game1] RootCollider is missing")
		return
	end
	if not newNavigationRoot or not newNavigationRoot:IsA("BasePart") then
		warn("[game1] NavigationRoot is missing")
		return
	end
	if not newManager or not newManager:IsA("ControllerManager") then
		warn("[game1] ControllerManager is missing")
		return
	end

	local newGround = newManager:WaitForChild("GroundController", 10)
	local newAir = newManager:WaitForChild("AirController", 10)
	local newSensorPart = newCharacter:WaitForChild("GroundSensorPart", 10)
	local newSensor = newSensorPart and newSensorPart:WaitForChild("GroundSensor", 10)
	if not newGround or not newGround:IsA("GroundController") then
		warn("[game1] GroundController is missing")
		return
	end
	if not newAir or not newAir:IsA("AirController") then
		warn("[game1] AirController is missing")
		return
	end
	if not newSensor or not newSensor:IsA("ControllerPartSensor") then
		warn("[game1] GroundSensor is missing")
		return
	end

	if newManager.RootPart ~= newNavigationRoot then
		warn("[game1] ControllerManager.RootPart is not NavigationRoot")
		return
	end

	character = newCharacter
	-- Equip publishes MeleeArcAngle; resolve the inner-sector allowance once
	-- per weapon change, never inside the movement/render loop.
	local function refreshMeleeFacing()
		meleeMaxResidualYaw = MeleeFacingPolicy.MaxResidualYaw(newCharacter:GetAttribute("MeleeArcAngle"))
	end
	refreshMeleeFacing()
	meleeArcConnection = newCharacter:GetAttributeChangedSignal("MeleeArcAngle"):Connect(refreshMeleeFacing)
	root = newRoot
	navigationRoot = newNavigationRoot
	controllerManager = newManager
	groundController = newGround
	airController = newAir
	groundSensor = newSensor
	movementMode = "Run"
	movementDirectionMode = "Forward"
	newManager.BaseMoveSpeed = baseMoveSpeedForCurrentState(newCharacter)
	newCharacter:SetAttribute("AnimationMovementMode", movementMode)
	newCharacter:SetAttribute("AttackMovementActive", false)
	newCharacter:SetAttribute("AnimationMovementDirection", movementDirectionMode)
	newCharacter:SetAttribute("Swimming", false)
	newCharacter:SetAttribute("MovementState", "Idle")
	newCharacter:SetAttribute("MovementStateAuthority", "ClientDerivedPresentation")
	-- Movement owns jump state; animation only reads these presentation attributes.
	newCharacter:SetAttribute("AnimationAirborne", false)
	newCharacter:SetAttribute("AnimationJumpSequence", 0)
	for _, attribute in ipairs({"RunSpeed"}) do
		newCharacter:GetAttributeChangedSignal(attribute):Connect(function()
			if character == newCharacter and controllerManager and newCharacter:GetAttribute("Swimming") ~= true then
				controllerManager.BaseMoveSpeed = baseMoveSpeedForCurrentState(newCharacter)
			end
		end)
	end

	print("[game1] Custom movement bound")
end

local function held(group): boolean
    return keysDown[group[1]] == true or (group[2] ~= nil and keysDown[group[2]] == true)
end

local function manualMovementHeld(): boolean
    local bindings = CharacterConfig.InputBindings
    return touchMovementActive or jumpRequested or touchJumpHeld or held(bindings.Jump)
        or held(bindings.MoveLeft) or held(bindings.MoveRight)
        or held(bindings.MoveForward) or held(bindings.MoveBackward)
end

local function inputAxis(): Vector2
	if touchMovementActive then
		return touchAxis
	end
	local x = 0
	local y = 0

	if held(CharacterConfig.InputBindings.MoveLeft) then
		x -= 1
	end
	if held(CharacterConfig.InputBindings.MoveRight) then
		x += 1
	end
	if held(CharacterConfig.InputBindings.MoveForward) then
		y += 1
	end
	if held(CharacterConfig.InputBindings.MoveBackward) then
		y -= 1
	end

	local axis = Vector2.new(x, y)
	if axis.Magnitude > 1 then
		axis = axis.Unit
	end
	return axis
end

local function cameraRelativeDirection(axis: Vector2): Vector3
	if axis.Magnitude <= 0 then
		return Vector3.zero
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		return Vector3.zero
	end

	local look = camera.CFrame.LookVector
	local right = camera.CFrame.RightVector
	local forwardFlat = Vector3.new(look.X, 0, look.Z)
	local rightFlat = Vector3.new(right.X, 0, right.Z)

	if forwardFlat.Magnitude < 0.001 or rightFlat.Magnitude < 0.001 then
		return Vector3.zero
	end

	forwardFlat = forwardFlat.Unit
	rightFlat = rightFlat.Unit

	local direction = forwardFlat * axis.Y + rightFlat * axis.X
	if direction.Magnitude > 1 then
		direction = direction.Unit
	end
	return direction
end

local function isGrounded(): boolean
	return not Swim.IsJumpSuspended() and groundSensor ~= nil and groundSensor.SensedPart ~= nil
end

local function walkModifierDown(): boolean
	return UserInputService:IsKeyDown(CharacterConfig.InputBindings.WalkModifier[1])
		or UserInputService:IsKeyDown(CharacterConfig.InputBindings.WalkModifier[2])
end

local function cameraForwardDirection(): Vector3
	local camera = Workspace.CurrentCamera
	if not camera then
		return Vector3.zero
	end

	local look = camera.CFrame.LookVector
	local forwardFlat = Vector3.new(look.X, 0, look.Z)
	if forwardFlat.Magnitude < 0.001 then
		return Vector3.zero
	end
	return forwardFlat.Unit
end

local function flatUnit(direction: Vector3): Vector3?
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude <= 0.001 then
		return nil
	end
	return flat.Unit
end

-- Compare aim with requested travel, NEVER the rotating physical root.
-- Keep analog magnitude and camera-relative travel untouched; the existing
-- animation direction is also the hysteresis state (no additional scheduler).
local BACKPEDAL_COS = math.cos(AttackConfig.MovingTorsoYawLimit)
local BACKPEDAL_EXIT_COS = math.cos(AttackConfig.BackpedalExitAngle)
local function backwardLocomotion(moveDirection: Vector3): boolean
	if not attackMovementRunning() then return false end
	local travel = flatUnit(moveDirection)
	local aim = flatUnit(aimFacingTargetDirection or cameraForwardDirection())
	local threshold = movementDirectionMode == "Backward" and BACKPEDAL_EXIT_COS or BACKPEDAL_COS
	return travel ~= nil and aim ~= nil and travel:Dot(aim) <= threshold
end

local function signedYaw(fromDirection: Vector3, toDirection: Vector3): number
	local from = flatUnit(fromDirection)
	local to = flatUnit(toDirection)
	if not from or not to then
		return 0
	end
	return math.atan2(from:Cross(to).Y, math.clamp(from:Dot(to), -1, 1))
end

local function rotateYaw(direction: Vector3, angle: number): Vector3
	return CFrame.fromAxisAngle(Vector3.yAxis, angle):VectorToWorldSpace(direction)
end

local function smoothStep01(value: number): number
	local t = math.clamp(value, 0, 1)
	return t * t * (3 - 2 * t)
end

local function clearAimFacingCompensation()
	aimFacingActive = false
	aimFacingLive = false
	aimFacingStartedAt = 0
	aimFacingEndsAt = 0
	aimFacingStartDirection = nil
	aimFacingTargetDirection = nil
	aimFacingMaxResidualYaw = 0
end

local function applyStationaryFacing(facing: Vector3)
    if not navigationRoot or not controllerManager then return end
	-- Avoid unnecessary writes to the physical assembly when the root already
	-- faces the cached sector-safe direction (the common attack case).
	local currentFacing = flatUnit(navigationRoot.CFrame.LookVector)
	if currentFacing and currentFacing:Dot(facing) > 0.999999 then return end

	-- ControllerManager does not reliably rotate a completely stationary custom
	-- character just from FacingDirection. Rotate the physical NavigationRoot; the
	-- gameplay RootCollider and Visual follow through their welds without changing
	-- their vertical offsets.
	local position = navigationRoot.Position
	navigationRoot.CFrame = CFrame.lookAt(position, position + facing, Vector3.yAxis)
	controllerManager.FacingDirection = facing
end

local function applyAimFacingCompensation(now: number, deltaTime: number, moving: boolean)
	if not aimFacingActive or not navigationRoot or not controllerManager then
		return
	end
	local startDirection = aimFacingStartDirection
	local targetDirection = aimFacingTargetDirection
	if not startDirection or not targetDirection then
		return
	end

	local facing: Vector3?
	if aimFacingLive then
		if now >= aimFacingEndsAt then
			clearAimFacingCompensation()
			return
		end
		-- All moving attacks leave physical yaw and pelvis to ControllerManager;
		-- only the shared spine bridge follows the saved camera reticle.
		if moving then return end
		local current = flatUnit(navigationRoot.CFrame.LookVector)
		if not current then return end
		-- Only turn the planted root by yaw that the spine cannot cover.
		-- Unlike the old one-shot target, this residual is updated until the
		-- complete bow animation ends, including after Release.
		local yaw = signedYaw(current, targetDirection)
		local overflow = yaw - math.clamp(yaw, -aimFacingMaxResidualYaw, aimFacingMaxResidualYaw)
		if math.abs(overflow) <= 0.0001 then return end
		local response = 4 / math.max(0.05, AttackConfig.FacingTurnSeconds)
		local blend = 1 - math.exp(-response * math.max(0, deltaTime))
		facing = flatUnit(rotateYaw(current, overflow * blend))
	else
		local duration = math.max(0.001, aimFacingEndsAt - aimFacingStartedAt)
		local alpha = smoothStep01((now - aimFacingStartedAt) / duration)
		local delta = signedYaw(startDirection, targetDirection)
		facing = flatUnit(rotateYaw(startDirection, delta * alpha))
	end
	if not facing then return end
	if moving then
		-- ControllerManager owns locomotion and physical yaw during melee runs.
		-- Rewriting NavigationRoot.CFrame every frame resets the moving assembly's
		-- physics pose and fights the controller. The facing request remains active
		-- until HitEnd, but movement velocity is never overwritten by aiming.
		controllerManager.FacingDirection = facing
		return
	end
	applyStationaryFacing(facing)
end

local function applyMovementMode(walkModifierActive: boolean, backwardActive: boolean)
    if character and character:GetAttribute("Swimming") == true then return end
	-- During an attack the equipped weapon profile owns both the lower-body
	-- locomotion family and the physical movement fraction. This mirrors the
	-- RobloxLineage upper-body-over-live-locomotion contract: attacks never plant
	-- the legs unless the player actually stops moving.
	local attackActive = attackMovementRunning()
	local walkActive = walkModifierActive or backwardActive
	local nextMode = if walkActive then "Walk" else (attackActive and attackMovementMode or "Run")
	local nextDirectionMode = backwardActive and "Backward" or "Forward"
	if controllerManager and character then
		if attackActive then
			local attackSpeed = CharacterMovementConfig.RobloxSpeedAtRunMultiplier(
				character:GetAttribute("CharacterArchetype"),
				character:GetAttribute("RunSpeed"),
				attackMovementRunSpeedMultiplier
			)
			controllerManager.BaseMoveSpeed = if walkActive then math.min(attackSpeed,
				CharacterMovementConfig.RobloxSpeed(character:GetAttribute("CharacterArchetype"),
					character:GetAttribute("RunSpeed"), "Walk")) else attackSpeed
		else
			controllerManager.BaseMoveSpeed = CharacterMovementConfig.RobloxSpeed(
				character:GetAttribute("CharacterArchetype"),
				character:GetAttribute("RunSpeed"),
				nextMode
			)
		end
        if not attackActive and nextMode == "Run" and character:GetAttribute("GameplayTestHubRunMultiplier") == 3 then
            controllerManager.BaseMoveSpeed *= 3
        end
        controllerManager.BaseMoveSpeed *= math.clamp(tonumber(character:GetAttribute("SkillMoveMultiplier")) or 1,0,1)
	end
	if character and movementMode ~= nextMode then
		movementMode = nextMode
		character:SetAttribute("AnimationMovementMode", nextMode)
	end
	if character and movementDirectionMode ~= nextDirectionMode then
		movementDirectionMode = nextDirectionMode
		character:SetAttribute("AnimationMovementDirection", nextDirectionMode)
	end
	if character then
		local movingMagnitude = if controllerManager then controllerManager.MovingDirection.Magnitude else 0
		local derivedMovement = if movingMagnitude <= 0.001 then "Idle" else nextMode
		if character:GetAttribute("MovementState") ~= derivedMovement then
			character:SetAttribute("MovementState", derivedMovement)
		end
	end
end

local function performJump()
	if not navigationRoot or not controllerManager or not airController then
		return
	end
    local swimming = character and character:GetAttribute("Swimming") == true
	if (not swimming and not isGrounded()) or os.clock() < airLockUntil or jumpInFlight then
		return
	end
	local upwardSpeed = navigationRoot.AssemblyLinearVelocity:Dot(Vector3.yAxis)
    local targetVelocity = CharacterConfig.JumpVelocity * math.sqrt(JumpSettings.heightMultiplier)
    if swimming then targetVelocity = SwimPolicy.JumpVelocity(targetVelocity, SwimSettings.jumpHeightMultiplier) end
	local deltaVelocity = math.max(targetVelocity - upwardSpeed, 0)
	if deltaVelocity > 0 then
        if swimming then Swim.BeginJump(character,navigationRoot) end
        controllerManager.ActiveController = airController
        jumpInFlight = true
        airLockUntil = os.clock() + CharacterConfig.JumpGroundIgnoreTime
		navigationRoot:ApplyImpulse(Vector3.yAxis * navigationRoot.AssemblyMass * deltaVelocity)
		-- Only a real impulse starts the presentation, never an unaccepted input.
		if character then
			character:SetAttribute("AnimationJumpSequence", (tonumber(character:GetAttribute("AnimationJumpSequence")) or 0) + 1)
			character:SetAttribute("AnimationAirborne", true)
		end
	end
end

local function updateJumpDescent()
    local force = fallForce
    local actorRoot = navigationRoot
    if not actorRoot or not character then return end
    if character:GetAttribute("LifeState") ~= "Alive" then
        if force then force.Enabled = false end
        jumpInFlight = false
        character:SetAttribute("AnimationAirborne", false)
        return
    end
    if jumpInFlight and isGrounded() and os.clock() >= airLockUntil then
        jumpInFlight = false
        character:SetAttribute("AnimationAirborne", false)
        if force then force.Enabled = false end
        return
    end
    if not force then return end
    local downward = actorRoot.AssemblyLinearVelocity.Y <= 0
    local slow = JumpSettings.descentTimeMultiplier
    local enabled = jumpInFlight and downward and math.abs(slow - 1) > 0.0001
    if enabled then
        -- Net acceleration downward is g / slow², after the jump apex.
        -- This force is positive for slow > 1, negative for slow < 1.
        force.Force = Vector3.yAxis * actorRoot.AssemblyMass * Workspace.Gravity * (1 - 1 / (slow * slow))
    end
    force.Enabled = enabled
end

local function updateSwimming(direction: Vector3, deltaTime: number): boolean
    local wasSwimming = character:GetAttribute("Swimming") == true
    if not Swim.Update(character, navigationRoot, controllerManager, airController, groundSensor, direction, deltaTime) then
        if wasSwimming then
            controllerManager.BaseMoveSpeed = baseMoveSpeedForCurrentState(character)
            controllerManager.ActiveController = if isGrounded() then groundController else airController
            character:SetAttribute("MovementState", "Idle")
        end
        return false
    end
    jumpInFlight = false
    airLockUntil = 0
    if fallForce then fallForce.Enabled = false end
    movementDirectionMode = "Forward"
    if attackMovementActive then
        attackMovementActive = false
        attackMovementEndsAt = 0
        character:SetAttribute("AttackMovementActive", false)
    end
    return true
end

local function isMovementLocked(now: number): boolean
    return socialMovementLocked or now < movementLockUntil
        or (character ~= nil and (character:GetAttribute("SkillMoveMultiplier") == 0
            or character:GetAttribute("SkillCastMovementSerial") ~= nil))
end

local function acceptsAutomaticTravel(): boolean
    return character ~= nil and character:GetAttribute("Swimming") ~= true
        and character:GetAttribute("SkillStunned") ~= true and not manualMovementHeld() and isGrounded()
end

local function stopInputMotion()
    if controllerManager then controllerManager.MovingDirection = Vector3.zero end
    -- Publish the existing locomotion state without touching impulse, airborne
    -- or action owners. The swimming controller still owns water locomotion.
    if character and character.Parent and (character:GetAttribute("LifeState") or "Alive") == "Alive"
        and character:GetAttribute("Swimming") ~= true and character:GetAttribute("MovementState") ~= "Idle" then
        character:SetAttribute("MovementState", "Idle")
    end
end

local function suspendWorldInput()
    table.clear(keysDown)
    touchAxis = Vector2.zero
    touchMovementActive = false
    automaticDirection = nil
    automaticFacing = nil
    jumpRequested = false
    touchJumpHeld = false
    stopInputMotion()
end

local function updateMovement(deltaTime: number)
	if not character or not character.Parent then
		clearCharacter()
		return
	end
	if not root or not navigationRoot or not controllerManager or not groundController or not airController or not groundSensor then
		return
	end

	if character and tostring(character:GetAttribute("LifeState") or "Alive") ~= "Alive" then
        Swim.Reset() -- keep the local Swimming latch for the death clip
        if fallForce then fallForce.Enabled = false end
        jumpInFlight = false
        character:SetAttribute("AnimationAirborne", false)
		controllerManager.MovingDirection = Vector3.zero
		if character:GetAttribute("MovementState") ~= "Idle" then
			character:SetAttribute("MovementState", "Idle")
		end
		return
	end

    if UiInputGuard.IsWorldSuspended() then
        suspendWorldInput()
        if updateSwimming(Vector3.zero, deltaTime) then return end
        updateJumpDescent()
        return
    end
	if UserInputService:GetFocusedTextBox() then
        automaticDirection = nil
        automaticFacing = nil
        jumpRequested = false
        stopInputMotion()
        if updateSwimming(Vector3.zero, deltaTime) then return end
		updateJumpDescent()
		return
	end

	local now = os.clock()
	local axis = inputAxis()
	-- All attacks use camera-relative travel. Lower-body facing follows the
	-- travel vector, except the rear attack sector (135/130-degree hysteresis).
	local liveAttackAim = aimFacingActive and aimFacingLive
	local movementLocked = isMovementLocked(now)
	local moveDirection = Vector3.zero
	if not movementLocked then
		moveDirection = cameraRelativeDirection(axis)
        if automaticDirection and axis.Magnitude == 0 and acceptsAutomaticTravel() then
            moveDirection = automaticDirection
        end
	end
	if updateSwimming(moveDirection, deltaTime) then
        if jumpRequested or touchJumpHeld then
            jumpRequested = false
            if not movementLocked and character:GetAttribute("SkillStunned") ~= true then performJump() end
        end
        return
    end
	local backwardActive = backwardLocomotion(moveDirection)
	controllerManager.MovingDirection = moveDirection
	-- Derive the leg animation from THIS frame's input, not the previous
	-- ControllerManager.MovingDirection (which caused a one-frame planted step).
	applyMovementMode(forcedWalk or walkModifierDown(), backwardActive)
	if movementLocked then
		jumpRequested = false
		-- Stop horizontal carry immediately and keep the attack planted in place.
		-- Preserve vertical velocity so gravity/falling still behaves normally.
		local velocity = navigationRoot.AssemblyLinearVelocity
		navigationRoot.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
	end

	if liveAttackAim and moveDirection.Magnitude > 0.001 then
		-- Bow and melee use the SAME lower-body authority while moving.
		-- Strafe/diagonal tracks face travel; backward movement keeps the
		-- feet facing opposite travel with the existing reversed gait.
		local lowerBodyFacing = if backwardActive then -moveDirection.Unit else moveDirection
		if lowerBodyFacing.Magnitude > 0.001 then
			controllerManager.FacingDirection = lowerBodyFacing
		end
	elseif aimFacingActive and not aimFacingLive and aimFacingTargetDirection then
		-- Non-live facing remains for stationary/explicit locked-facing callers.
		controllerManager.FacingDirection = aimFacingTargetDirection
	elseif facingLockDirection and now < facingLockUntil then
		-- Original melee facing lock. Camera orbit remains owned
		-- exclusively by CameraController, irrespective of the equipped weapon.
		controllerManager.FacingDirection = facingLockDirection
	else
		if facingLockDirection then
			facingLockDirection = nil
			facingLockUntil = 0
		end
		if moveDirection.Magnitude > 0.001 then
			controllerManager.FacingDirection = if backwardActive then -moveDirection.Unit else moveDirection
		end
	end
	-- Live aim only rotates the stationary root; moving yaw belongs to travel.
	applyAimFacingCompensation(now, deltaTime, moveDirection.Magnitude > 0.001)
    if automaticFacing and not aimFacingActive and not attackMovementRunning(now)
        and not movementLocked and moveDirection.Magnitude <= .001 and acceptsAutomaticTravel() then
        local current = flatUnit(navigationRoot.CFrame.LookVector)
        local desired = flatUnit(automaticFacing)
        if current and desired then
            local blend = 1 - math.exp(-4 / math.max(.05, AttackConfig.FacingTurnSeconds) * math.max(0, deltaTime))
            applyStationaryFacing(rotateYaw(current, signedYaw(current, desired) * blend))
        end
    end

	if now >= airLockUntil then
		if isGrounded() then
			controllerManager.ActiveController = groundController
		else
			controllerManager.ActiveController = airController
		end
	end

	if jumpRequested or (touchJumpHeld and not jumpInFlight and now >= airLockUntil and isGrounded()) then
		jumpRequested = false
		if not movementLocked then
			performJump()
		end
	end
	updateJumpDescent()
end

-- Apply after the existing ground/air/swim input owner, including early-return paths.
-- Only local horizontal travel is clipped; facing and vertical physics are untouched.
local function simulateMovement(deltaTime: number)
    updateMovement(deltaTime)
    if character and character.Parent and navigationRoot and navigationRoot.Parent
        and not navigationRoot.Anchored and controllerManager
        and tostring(character:GetAttribute("LifeState") or "Alive") == "Alive" then
        MonsterContact.Limit(navigationRoot, controllerManager, deltaTime)
    end
end

function MovementController.SetAutomaticDirection(direction: Vector3?)
    automaticDirection = direction
end

function MovementController.SetAutomaticFacing(direction: Vector3?)
    automaticFacing = direction
end

function MovementController.CanAutomaticTravel(): boolean
    return acceptsAutomaticTravel()
end

function MovementController.CanAutomaticAttack(): boolean
    return character ~= nil and not isMovementLocked(os.clock())
end

function MovementController.SetTouchMovement(axis: Vector2, active: boolean)
	-- A finger owns the movement input until release, even at the stick's neutral point.
	touchMovementActive = active == true
	if not touchMovementActive then
		touchAxis = Vector2.zero
	else
		local magnitude = axis.Magnitude
		touchAxis = if magnitude > 1 then axis.Unit else axis
	end
end

function MovementController.SetTouchJumpHeld(held: boolean)
	touchJumpHeld = held
end

function MovementController.RequestJump()
	-- Same jump path as Space; grounding and attack locks are checked in updateMovement.
	if not UiInputGuard.IsWorldSuspended() and not UserInputService:GetFocusedTextBox() then
		jumpRequested = true
	end
end

function MovementController.IsMoving(): boolean
	if isMovementLocked(os.clock()) then
		return false
	end
	return inputAxis().Magnitude > 0.001
end

function MovementController.BeginAttackMovement(weaponType: any, duration: number): any
	local resolved = WeaponAttackMovement.Resolve(weaponType)
	attackMovementActive = true
	attackMovementEndsAt = os.clock() + math.max(0.05, tonumber(duration) or 0.05)
	attackMovementMode = tostring(resolved.locomotionMode or "Run")
	attackMovementRunSpeedMultiplier = math.clamp(tonumber(resolved.runSpeedMultiplier) or 1, 0, 2)
	if character then
		character:SetAttribute("AttackMovementActive", true)
		character:SetAttribute("AttackMovementLocomotionMode", attackMovementMode)
		character:SetAttribute("AttackMovementRunSpeedMultiplier", attackMovementRunSpeedMultiplier)
	end
	if controllerManager and character then
		local axis = inputAxis()
		applyMovementMode(forcedWalk or walkModifierDown(), backwardLocomotion(cameraRelativeDirection(axis)))
	end
	return resolved
end

function MovementController.EndAttackMovement()
	attackMovementActive = false
	attackMovementEndsAt = 0
	if character then
		character:SetAttribute("AttackMovementActive", false)
	end
	if controllerManager and character then
		local axis = inputAxis()
		applyMovementMode(forcedWalk or walkModifierDown(), backwardLocomotion(cameraRelativeDirection(axis)))
	end
end

function MovementController.BeginForcedWalk()
	forcedWalk = true
	if controllerManager and character then
		applyMovementMode(true, false)
	end
end

function MovementController.EndForcedWalk()
	forcedWalk = false
	if controllerManager and character then
		local axis = inputAxis()
		applyMovementMode(walkModifierDown(), backwardLocomotion(cameraRelativeDirection(axis)))
	end
end

function MovementController.LockMovement(duration: number)
	movementLockUntil = math.max(movementLockUntil, os.clock() + math.max(0.05, tonumber(duration) or 0.05))
	jumpRequested = false
	if controllerManager then
		controllerManager.MovingDirection = Vector3.zero
	end
	if navigationRoot then
		local velocity = navigationRoot.AssemblyLinearVelocity
		navigationRoot.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
	end
end

function MovementController.SetSocialMovementLocked(locked: boolean)
    socialMovementLocked = locked
    if not locked then return end
    jumpRequested = false
    if controllerManager then controllerManager.MovingDirection = Vector3.zero end
    if navigationRoot then
        local velocity = navigationRoot.AssemblyLinearVelocity
        navigationRoot.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
    end
end

function MovementController.UnlockMovement()
	movementLockUntil = 0
end

function MovementController.LockFacing(direction: Vector3, duration: number)
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude <= 0.001 then
		return
	end
	facingLockDirection = flat.Unit
	facingLockUntil = os.clock() + math.max(0.05, tonumber(duration) or 0.05)
	if controllerManager then
		controllerManager.FacingDirection = facingLockDirection
	end
end

function MovementController.UnlockFacing()
	facingLockDirection = nil
	facingLockUntil = 0
end

function MovementController.MeleeMaxResidualYaw(): number
	return meleeMaxResidualYaw
end

function MovementController.BeginAimFacingCompensation(duration: number, maxResidualYaw: number, live: boolean?)
	if not root then
		return false
	end
	local startDirection = flatUnit(root.CFrame.LookVector)
	if not startDirection then
		return false
	end
	local now = os.clock()
	aimFacingActive = true
	aimFacingLive = live == true
	aimFacingStartedAt = now
	aimFacingEndsAt = now + math.max(0.05, tonumber(duration) or 0.05)
	aimFacingStartDirection = startDirection
	aimFacingTargetDirection = startDirection
	aimFacingMaxResidualYaw = math.max(0, tonumber(maxResidualYaw) or 0)
	return true
end

function MovementController.UpdateAimFacingCompensation(aimDirection: Vector3)
	if not aimFacingActive then
		return false
	end
	local aim = flatUnit(aimDirection)
	if not aim then return false end
	if aimFacingLive then
		-- Keep the live camera target for the torso. Physical root compensation
		-- happens only if planted and only beyond the allowable torso yaw.
		aimFacingTargetDirection = aim
		return true
	end
	local startDirection = aimFacingStartDirection
	if not startDirection then return false end

	-- The melee remainder is cached from the equipped arc, NOT just the
	-- anatomical torso limit. The attack sector must include the reticle.
	local fullYaw = signedYaw(startDirection, aim)
	local torsoYaw = math.clamp(fullYaw, -aimFacingMaxResidualYaw, aimFacingMaxResidualYaw)
	local rootYaw = fullYaw - torsoYaw
	aimFacingTargetDirection = flatUnit(rotateYaw(startDirection, rootYaw)) or startDirection
	return true
end

function MovementController.EndAimFacingCompensation()
	clearAimFacingCompensation()
end

function MovementController.IsAimFacingCompensationActive(): boolean
	return aimFacingActive
end

function MovementController.Start()
	if started then
		return
	end
	started = true

    local playerGui = localPlayer:WaitForChild("PlayerGui")
    playerGui:GetAttributeChangedSignal("Game1InventoryInputBlocked"):Connect(function()
        if UiInputGuard.IsWorldSuspended() then suspendWorldInput() end
    end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if UiInputGuard.BlocksWorldInput(input, gameProcessed) then
			return
		end

		if input.UserInputType == Enum.UserInputType.Keyboard then
			keysDown[input.KeyCode] = true
			if input.KeyCode == CharacterConfig.InputBindings.Jump[1] then
				MovementController.RequestJump()
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			keysDown[input.KeyCode] = nil
		end
	end)

	localPlayer.CharacterAdded:Connect(bindCharacter)
	localPlayer.CharacterRemoving:Connect(function(removingCharacter)
		if removingCharacter == character then
			clearCharacter()
		end
	end)

	if localPlayer.Character then
		task.spawn(bindCharacter, localPlayer.Character)
	end

	RunService.PreSimulation:Connect(PerformanceProbe.Wrap("Character.Movement", simulateMovement))
end

return MovementController
