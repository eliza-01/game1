local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CombatShared = Shared:WaitForChild("combat")
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local AimPitchGeometry = require(CombatShared:WaitForChild("AimPitchGeometry"))
local Phase = require(CombatShared:WaitForChild("AttackPresentationPhase"))
local CameraController = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CameraController"))
local CharacterUpperBodyRig = require(script.Parent.Parent:WaitForChild("character")
    :WaitForChild("animation"):WaitForChild("CharacterUpperBodyRig"))

local AimAngleState = require(script.Parent:WaitForChild("AimAngleState"))
local AimPoseController = {}

local localPlayer = Players.LocalPlayer
local started = false
local character: Model? = nil
local root: BasePart? = nil
local aimBone: Bone? = nil
local previousProcedural: { [Bone]: CFrame } = {}
local targetPosition: Vector3? = nil
local presentationAimDirection: Vector3? = nil
local activeUntil = 0
local angles = AimAngleState.New()
local observers = {}

local RETICLE_GUI_NAME = "Game1AimReticle"

local function ensureReticle()
    local playerGui = localPlayer:WaitForChild("PlayerGui")
    local existing = playerGui:FindFirstChild(RETICLE_GUI_NAME)
    if existing then
        return
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = RETICLE_GUI_NAME
    gui.IgnoreGuiInset = true
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 50
    gui:SetAttribute("WorldInputPassthrough", true)

    local dot = Instance.new("Frame")
    dot.Name = "Dot"
    dot.AnchorPoint = Vector2.new(0.5, 0.5)
    local cursor = CameraController.CursorPoint()
    dot.Position = UDim2.fromScale(cursor.X, cursor.Y)
    dot.Size = UDim2.fromOffset(5, 5)
    dot.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
    dot.BorderSizePixel = 0
    dot.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = dot

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(20, 20, 20)
    stroke.Thickness = 1
    stroke.Transparency = 0.15
    stroke.Parent = dot

    -- The range marker follows the existing cursor anchor on every device.
    local cross = Instance.new("Frame")
    cross.Name = "BowRangeCross"
    cross.AnchorPoint = Vector2.new(0.5, 0.5)
    cross.Position = UDim2.fromScale(0.5, 0.5)
    cross.Size = UDim2.fromOffset(15, 15)
    cross.BackgroundTransparency = 1
    cross.Visible = false
    cross.Parent = dot
    for _, rotation in ipairs({45, -45}) do
        local line = Instance.new("Frame")
        line.AnchorPoint = Vector2.new(0.5, 0.5)
        line.Position = UDim2.fromScale(0.5, 0.5)
        line.Size = UDim2.fromOffset(15, 3)
        line.BackgroundColor3 = Color3.fromRGB(255, 65, 65)
        line.BorderSizePixel = 0
        line.Rotation = rotation
        line.ZIndex = 2
        line.Parent = cross
        local outline = Instance.new("UIStroke")
        outline.Color = Color3.fromRGB(25, 10, 10)
        outline.Thickness = 1
        outline.Parent = line
    end

    gui.Parent = playerGui
end

local function flatUnit(direction: Vector3): Vector3?
    local flat = Vector3.new(direction.X, 0, direction.Z)
    if flat.Magnitude <= 0.001 then
        return nil
    end
    return flat.Unit
end

local function signedYaw(fromDirection: Vector3, toDirection: Vector3): number
    local from = flatUnit(fromDirection)
    local to = flatUnit(toDirection)
    if not from or not to then
        return 0
    end
    return math.atan2(from:Cross(to).Y, math.clamp(from:Dot(to), -1, 1))
end

local function findAimBone(model: Model): (Bone?, string?)
    local visual = model:FindFirstChild("Visual")
    if not visual or not visual:IsA("Model") then
        return nil, "Visual model is missing"
    end
    return CharacterUpperBodyRig.ResolveBridge(visual)
end

local function parentWorldCFrame(bone: Bone): CFrame?
    local parent = bone.Parent
    if not parent then
        return nil
    end
    if parent:IsA("Bone") then
        return parent.TransformedWorldCFrame
    end
    if parent:IsA("BasePart") then
        return parent.CFrame
    end
    return nil
end

local function clearCharacter()
    character = nil
    root = nil
    aimBone = nil
    targetPosition = nil
    presentationAimDirection = nil
    activeUntil = 0
    angles = AimAngleState.New()
    -- PreAnimation removes all previous deltas, including observers.
end

local function bindCharacter(newCharacter: Model)
    clearCharacter()
    character = newCharacter
    local newRoot = newCharacter:WaitForChild("RootCollider", 10)
    if not newRoot or not newRoot:IsA("BasePart") then
        warn("[game1][aim] RootCollider is missing")
        return
    end
    root = newRoot
    local resolvedBone, resolveError = findAimBone(newCharacter)
    aimBone = resolvedBone
    if not aimBone then
        warn("[game1][aim] no compatible upper-body aim pivot; root facing still works: " .. tostring(resolveError))
    else
        print(("[game1][aim] world-space aim pivot ready: %s"):format(aimBone.Name))
    end
end

local function restorePreviousProcedural()
    for bone, delta in pairs(previousProcedural) do
        if bone.Parent then
            -- Remove exactly the world-space layer written after the previous
            -- Animator evaluation. The next Animator pass is then free to produce
            -- the new attack/combat-idle source pose before aim is applied again.
            bone.Transform = delta:Inverse() * bone.Transform
        end
    end
    table.clear(previousProcedural)
end

local function desiredTorsoAngles(currentRoot: BasePart?, target: Vector3?, rayDirection: Vector3?, movingAttack: boolean): (number, number, boolean)
    if not currentRoot or not currentRoot.Parent then return 0, 0, false end
    -- Bow and melee both receive a live attack-ray target through the entire
    -- attack. This cosmetic pose never determines server hit timing.
    if not target then return 0, 0, false end

    local direction = target - currentRoot.Position
    if direction.Magnitude < 0.01 then return 0, 0, false end
    local forward = flatUnit(currentRoot.CFrame.LookVector)
    local horizontal = flatUnit(direction)
    local yaw = if forward and horizontal then signedYaw(forward, horizontal) else 0
    -- The hit point may be above RootCollider even when the camera is looking
    -- DOWN (especially against a monster at point-blank range). Root-to-hit
    -- pitch would jerk the head upward; presentation pitch follows the actual
    -- reticle ray instead. Nearby downward aim fades toward level, while true
    -- upward aim and long-range vertical shots stay available.
    local pitch = AimPitchGeometry.Resolve(
        rayDirection, direction,
        AttackConfig.CloseAimPitchNeutralStuds, AttackConfig.CloseAimPitchFullStuds
    )
    -- Both weapons use the same bounded spine envelope. Movement owns the
    -- 135-degree reverse-gait switch; the visual aim also stays bounded while
    -- the physical root is turning, including on observing clients.
    local yawLimit = if movingAttack then AttackConfig.MovingTorsoYawLimit else AttackConfig.TorsoYawLimit
    return math.clamp(yaw, -yawLimit, yawLimit),
        math.clamp(pitch, -AttackConfig.TorsoPitchDownLimit, AttackConfig.TorsoPitchUpLimit), true
end

local function applyWorldAim(bone: Bone, currentRoot: BasePart?, yaw: number, pitch: number)
    if not currentRoot or (math.abs(yaw) <= 0.00001 and math.abs(pitch) <= 0.00001) then
        return
    end

    -- RobloxLineage applies aim in WORLD space at the first upper-body bridge,
    -- after Animator/source-attack composition. This avoids relying on imported
    -- Blender bone-local axes and leaves pelvis + both legs completely untouched.
    local parentWorld = parentWorldCFrame(bone)
    if not parentWorld then
        return
    end
    local animatedTransform = bone.Transform
    local animatedWorld = bone.TransformedWorldCFrame
    local position = animatedWorld.Position
    local animatedRotation = animatedWorld - position

    -- signedYaw() follows Roblox world handedness: a target to character-right
    -- produces negative yaw, which is also the world-Y rotation that turns -Z
    -- toward +X. Apply it directly; imported bone-local axes never enter the math.
    local yawRotation = CFrame.fromAxisAngle(Vector3.yAxis, yaw)
    -- Positive pitch raises the reticle; rotate about the character's current
    -- horizontal right axis *after* applying yaw. Never tilt the root or legs.
    local yawedForward = yawRotation:VectorToWorldSpace(currentRoot.CFrame.LookVector)
    local flatForward = flatUnit(yawedForward)
    local pitchAxis = if flatForward then flatForward:Cross(Vector3.yAxis) else Vector3.xAxis
    local pitchRotation = CFrame.fromAxisAngle(pitchAxis.Unit, pitch)
    local desiredWorld = CFrame.new(position) * (pitchRotation * yawRotation * animatedRotation)

    local currentLocal = parentWorld:ToObjectSpace(animatedWorld)
    local effectiveBase = currentLocal * animatedTransform:Inverse()
    local desiredLocal = parentWorld:ToObjectSpace(desiredWorld)
    local desiredTransform = effectiveBase:Inverse() * desiredLocal
    local delta = desiredTransform * animatedTransform:Inverse()
    bone.Transform = delta * animatedTransform
    previousProcedural[bone] = delta
end

local function stepPose(deltaTime: number)
    -- Hard interruptions belong to life/stun, not to the cosmetic return.
    -- Ordinary completion and bounce use the smooth return below.
    if character and (targetPosition or angles.tracking or angles.releaseAt)
        and (character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("SkillStunned") == true or character:GetAttribute("Swimming") == true) then
        targetPosition, presentationAimDirection, activeUntil = nil, nil, 0
        AimAngleState.Reset(angles)
    end
    local now = os.clock()
    local target = if now <= activeUntil then targetPosition else nil
    local moving = character ~= nil and tostring(character:GetAttribute("MovementState") or "Idle") ~= "Idle"
    local desiredYaw, desiredPitch, active = desiredTorsoAngles(root, target, presentationAimDirection, moving)
    local renderedYaw, renderedPitch = AimAngleState.Step(angles, now, deltaTime,
        desiredYaw, desiredPitch, active, AttackConfig.TorsoAimResponse,
        math.max(0, tonumber(AttackConfig.UpperBodyAttackExitBlendSeconds) or 0.30))

    local bone = aimBone
    if bone and bone.Parent then
        applyWorldAim(bone, root, renderedYaw, renderedPitch)
    end

    if character then
        character:SetAttribute("AimTorsoYawDegrees", math.deg(renderedYaw))
        character:SetAttribute("AimTorsoPitchDegrees", math.deg(renderedPitch))
        character:SetAttribute("AimPoseActive", active)
    end
end

-- Only accepted remote attacks (and their short release fade) are registered.
-- The same bridge maths follows native/legacy authored composition on each viewer.
function AimPoseController.DropObserver(model: Model)
    observers[model] = nil
end

function AimPoseController.SetObserver(model: Model, active: boolean)
    local entry = observers[model]
    if active then
        if not entry then
            entry = {angles = AimAngleState.New(), active = true}
            observers[model] = entry
        end
        entry.active = true
    elseif entry then
        entry.active = false
    end
end

local function stepObservers(dt: number)
    local now = os.clock()
    for model, entry in pairs(observers) do
        if not model.Parent or model:GetAttribute("LifeState") ~= "Alive" or model:GetAttribute("SkillStunned") == true then
            observers[model] = nil
            continue
        end
        local currentRoot = entry.root
        if not currentRoot or not currentRoot:IsDescendantOf(model) then
            currentRoot = model:FindFirstChild("RootCollider")
            entry.root = currentRoot
        end
        local bone = entry.bone
        if bone and not bone:IsDescendantOf(model) then
            bone, entry.bone = nil, nil
            entry.nextResolveAt = nil
        end
        if not bone and entry.active and now >= (entry.nextResolveAt or 0) then
            bone = findAimBone(model)
            entry.bone = bone
            entry.nextResolveAt = now + 0.25
        end
        local ray = model:GetAttribute(Phase.AimAttribute)
        local target, direction = nil, nil
        if entry.active and typeof(ray) == "CFrame" then
            direction = ray.LookVector
            target = ray.Position + direction * AttackConfig.MaxAimDistance
        end
        local moving = false
        if currentRoot and currentRoot:IsA("BasePart") then
            local velocity = currentRoot.AssemblyLinearVelocity
            moving = velocity.X * velocity.X + velocity.Z * velocity.Z > 0.01
        else
            currentRoot = nil
        end
        local yaw, pitch, active = desiredTorsoAngles(currentRoot, target, direction, moving)
        local renderedYaw, renderedPitch = AimAngleState.Step(entry.angles, now, dt, yaw, pitch, active,
            AttackConfig.TorsoAimResponse, math.max(0, tonumber(AttackConfig.UpperBodyAttackExitBlendSeconds) or 0.30))
        if bone then applyWorldAim(bone, currentRoot, renderedYaw, renderedPitch) end
        if not entry.active and not entry.angles.tracking and not entry.angles.releaseAt then observers[model] = nil end
    end
end

-- The existing composition scheduler is the sole caller of these phases.
-- Restore the additive aim before Animator, then apply it exactly once after
-- every local/remote authored-pose composition, including the exit frame.
AimPoseController.BeforeAnimation = restorePreviousProcedural
AimPoseController.AfterAnimation = PerformanceProbe.Wrap("Animation.AimPose", function(dt)
    stepPose(dt)
    stepObservers(dt)
end)

-- Only read by the bounded Studio trace. No additional frame work in game.
function AimPoseController.GetTraceState()
    return character, root, aimBone, angles.yaw, angles.pitch, angles.tracking, angles.releaseAt ~= nil
end

function AimPoseController.GetAimRay(): (Vector3?, Vector3?)
    -- Manual aim keeps the authored camera reticle offset.
    return CameraController.GetAimRay()
end

function AimPoseController.GetAimPosition(): Vector3?
    local origin, direction = AimPoseController.GetAimRay()
    if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" then
        return nil
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = character and { character } or {}
    local hit = Workspace:Raycast(origin, direction * AttackConfig.MaxAimDistance, params)
    return if hit then hit.Position else origin + direction * AttackConfig.MaxAimDistance
end

function AimPoseController.BeginAttack(target: Vector3, duration: number, attackDirection: Vector3?)
    if typeof(target) ~= "Vector3" then
        return
    end
    -- Both melee and bow receive continuous updates from AttackController.
    -- BeginAttack only seeds the first frame of the animation.
    local direction = attackDirection
    if not direction then local _, manualDirection = CameraController.GetAimRay(); direction = manualDirection end
    presentationAimDirection = if typeof(direction) == "Vector3" and direction.Magnitude > 1e-6
        then direction.Unit else nil
    targetPosition = target
    -- duration is the COMPLETE attack interval. The aim response controls how
    -- quickly we reach the angle; it is not a timer that releases the pose early.
    activeUntil = os.clock() + math.max(0.05, tonumber(duration) or 0.05)
end

function AimPoseController.UpdateTarget(target: Vector3, direction: Vector3?)
    if typeof(target) == "Vector3" and os.clock() <= activeUntil then
        targetPosition = target
        if typeof(direction) == "Vector3" and direction.Magnitude > 1e-6 then
            presentationAimDirection = direction.Unit
        end
    end
end

function AimPoseController.EndAttack()
    targetPosition = nil
    presentationAimDirection = nil
    activeUntil = 0
end

function AimPoseController.Start()
    if started then
        return
    end
    started = true
    task.spawn(ensureReticle)

    localPlayer.CharacterAdded:Connect(bindCharacter)
    localPlayer.CharacterRemoving:Connect(function(removing)
        if removing == character then
            clearCharacter()
        end
    end)
    if localPlayer.Character then
        task.spawn(bindCharacter, localPlayer.Character)
    end

end

return AimPoseController
