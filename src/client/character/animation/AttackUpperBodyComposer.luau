local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CombatShared = Shared:WaitForChild("combat")
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local CharacterUpperBodyRig = require(script.Parent:WaitForChild("CharacterUpperBodyRig"))
local NativePlayerLower = require(script.Parent:WaitForChild("NativePlayerLowerTrack"))
local PlayerPosePipeline = require(script.Parent:WaitForChild("PlayerPosePipeline"))

local localComposer

local function newComposer(isLocalOwner: boolean)
local AttackUpperBodyComposer = {}
local holdPose: (number) -> ()
local composePose: (number) -> ()
local active = false
local activeCharacter: Model? = nil
local targetBridge: Bone? = nil
local targetHost: BasePart? = nil
local sourceProxy: Model? = nil
local sourceBridge: Bone? = nil
local sourceHost: BasePart? = nil
local sourceAnimation: Animation? = nil
local sourceTrack: AnimationTrack? = nil
local sourcePlaybackSpeed = 1
local sourcePoseFrozen = false
local blendStartedAt = 0
local exitBlendStartedAt = 0
local exitBlendRequested = false
local upperPairs = {}
local native = nil
local nativeFinishCallback = nil
local nativeZeroRequested = false
local nativeZeroEvaluated = false
local nativeFinishDeadline = 0

local function findNamedBone(root: Instance, name: string): Bone?
	local object = root:FindFirstChild(name, true)
	return if object and object:IsA("Bone") then object else nil
end

local function nearestBasePart(instance: Instance?): BasePart?
	local current = instance
	while current do
		if current:IsA("BasePart") then
			return current
		end
		current = current.Parent
	end
	return nil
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

local function smoothstep(alpha: number): number
	local value = math.clamp(alpha, 0, 1)
	return value * value * (3 - 2 * value)
end

local function destroyProxy()
	PlayerPosePipeline.Unregister(AttackUpperBodyComposer)
    nativeFinishCallback = nil
    nativeZeroRequested = false
    nativeZeroEvaluated = false
    nativeFinishDeadline = 0
	if native then
		native:Destroy()
		native = nil
		sourceTrack = nil -- cache/replication owns this track
	end
	upperPairs = {}
	targetBridge = nil
	targetHost = nil
	sourceBridge = nil
	sourceHost = nil
	sourcePlaybackSpeed = 1
	sourcePoseFrozen = false
	blendStartedAt = 0
	exitBlendStartedAt = 0
	exitBlendRequested = false
	if sourceTrack then
		pcall(function()
			sourceTrack:Stop(0)
			sourceTrack:Destroy()
		end)
		sourceTrack = nil
	end
	if sourceAnimation then
		sourceAnimation:Destroy()
		sourceAnimation = nil
	end
	if sourceProxy then
		sourceProxy:Destroy()
		sourceProxy = nil
	end
	activeCharacter = nil
	active = false
end

local function prepareProxy(visual: Model): (Model?, Animator?, string?)
	local oldArchivable = visual.Archivable
	visual.Archivable = true
	local okClone, cloneOrError = pcall(function()
		return visual:Clone()
	end)
	visual.Archivable = oldArchivable
	if not okClone or not cloneOrError then
		return nil, nil, "could not clone Visual: " .. tostring(cloneOrError)
	end

	local proxy = cloneOrError :: Model
	proxy.Name = "__Game1AttackUpperBodyProxy"
	for _, object in proxy:GetDescendants() do
		if object:IsA("Bone") then
			-- Clone() can capture the currently evaluated locomotion pose. The proxy
			-- must contain only the source attack animation.
			object.Transform = CFrame.identity
		elseif object:IsA("BasePart") then
			object.Anchored = true
			object.CastShadow = false
			object.CanCollide = false
			object.CanTouch = false
			object.CanQuery = false
			object.Transparency = 1
			object.LocalTransparencyModifier = 1
		elseif object:IsA("RigidConstraint") then
			-- A private animation sampler must never constrain a real character.
			object:Destroy()
		elseif object:IsA("Decal") or object:IsA("Texture") then
			object.Transparency = 1
		elseif object:IsA("ParticleEmitter") or object:IsA("Trail") or object:IsA("Beam") then
			object.Enabled = false
		elseif object:IsA("Script") or object:IsA("LocalScript") then
			object:Destroy()
		end
	end

	local animationController = proxy:FindFirstChildWhichIsA("AnimationController", true)
	if not animationController then
		proxy:Destroy()
		return nil, nil, "attack source proxy has no AnimationController"
	end
	local animator = animationController:FindFirstChildWhichIsA("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = animationController
	end

	proxy.Parent = Workspace
	proxy:PivotTo(visual:GetPivot())
	return proxy, animator, nil
end

local function buildUpperPairs(proxy: Model, bridge: Bone): ({ any }, string?)
	local pairs = {}
	for _, targetObject in bridge:GetDescendants() do
		if targetObject:IsA("Bone") then
			local sourceObject = findNamedBone(proxy, targetObject.Name)
			if sourceObject then
				table.insert(pairs, {
					target = targetObject,
					source = sourceObject,
				})
			end
		end
	end
	if #pairs == 0 then
		return {}, "no upper-body descendant bones matched the source attack"
	end
	return pairs, nil
end

local function blendWeight(now: number): (number, boolean)
	local entrySeconds = math.max(0, tonumber(AttackConfig.UpperBodyAttackEntryBlendSeconds) or 0.10)
	local exitSeconds = math.max(0, tonumber(AttackConfig.UpperBodyAttackExitBlendSeconds) or 0.30)
	local entry = if entrySeconds > 0 then smoothstep((now - blendStartedAt) / entrySeconds) else 1
	if not exitBlendRequested then
		return entry, false
	end
	local exitLinear = if exitSeconds > 0 then math.clamp((now - exitBlendStartedAt) / exitSeconds, 0, 1) else 1
	return entry * (1 - smoothstep(exitLinear)), exitLinear >= 1
end

function AttackUpperBodyComposer.IsActive(): boolean
	return active
end

function AttackUpperBodyComposer.GetBridgeName(): string?
	return if active and targetBridge then targetBridge.Name else nil
end

function AttackUpperBodyComposer.GetExitBlendSeconds(): number
	return math.max(0, tonumber(AttackConfig.UpperBodyAttackExitBlendSeconds) or 0.30)
end

function AttackUpperBodyComposer.SetPlaybackSpeed(speed: number): boolean
	if not active or not sourceTrack then
		return false
	end
	sourcePoseFrozen = false
	sourcePlaybackSpeed = tonumber(speed) or 0
	if sourcePlaybackSpeed < 0 then
		-- A late HitEnd may overlap the normal exit blend. Bounce owns the pose
		-- from the contact frame backwards, so cancel any forward exit fade first.
		exitBlendRequested = false
		exitBlendStartedAt = 0
        nativeZeroRequested = false
        nativeZeroEvaluated = false
	end
	sourceTrack:AdjustSpeed(sourcePlaybackSpeed)
	return true
end

function AttackUpperBodyComposer.BeginExitBlend()
	if not active or exitBlendRequested then
		return
	end
	exitBlendRequested = true
	exitBlendStartedAt = os.clock()
    if native and native.owner and native.context.getEndAt then
        -- The accepted visual interval is absolute. A task.delay callback may
        -- arrive late; it must not shift the fade beyond the combat deadline.
        exitBlendStartedAt = math.min(exitBlendStartedAt,
            native.context.getEndAt() - AttackUpperBodyComposer.GetExitBlendSeconds())
    end
end

function AttackUpperBodyComposer.Begin(
    character: Model,
    descriptor: any,
    playbackSpeed: number,
    stillValid: (() -> boolean)?,
    playbackDuration: number?,
    nativeContext: any?
): (AnimationTrack?, string?, number?)
	local visual = character:FindFirstChild("Visual")
	if not visual or not visual:IsA("Model") then
		return nil, "visible character rig is missing"
	end
	local bridge, bridgeError = CharacterUpperBodyRig.ResolveBridge(visual)
	if not bridge then
		return nil, bridgeError or "upper-body bridge bone is missing"
	end
	local host = nearestBasePart(bridge)
	if not host then
		return nil, "upper-body bridge has no BasePart host"
	end

	if nativeContext then
		local prepared, reason = NativePlayerLower.Prepare(nativeContext, descriptor, bridge, host, stillValid)
		if not prepared then return nil, reason end
		if stillValid and not stillValid() then return nil, "native attack cancelled" end
		destroyProxy()
		native = prepared
		active, activeCharacter = true, character
		targetBridge, targetHost = bridge, host
		sourceTrack = prepared.attack
		sourcePlaybackSpeed = math.max(0.01, tonumber(playbackSpeed) or 1)
		if typeof(playbackDuration) == "number" and playbackDuration > 0.001 then
			sourcePlaybackSpeed = math.max(0.01, sourceTrack.Length / playbackDuration)
		end
		blendStartedAt = os.clock()
        local okStart, startError = pcall(prepared.Start, prepared, sourcePlaybackSpeed)
        if not okStart then destroyProxy(); return nil, "native start failed: " .. tostring(startError) end
		PlayerPosePipeline.Register(AttackUpperBodyComposer, holdPose, composePose)
		PlayerPosePipeline.Start(localComposer)
		return sourceTrack, nil, sourcePlaybackSpeed
	end

	local proxy, animator, proxyError = prepareProxy(visual)
	if not proxy or not animator then
		return nil, proxyError or "could not create attack source proxy"
	end
	local proxyBridge = findNamedBone(proxy, bridge.Name)
	if not proxyBridge then
		proxy:Destroy()
		return nil, "source proxy bridge bone is missing: " .. bridge.Name
	end
	local proxyHost = nearestBasePart(proxyBridge)
	if not proxyHost then
		proxy:Destroy()
		return nil, "source proxy bridge has no BasePart host"
	end
	local pairs, pairError = buildUpperPairs(proxy, bridge)
	if pairError then
		proxy:Destroy()
		return nil, pairError
	end

	local animation = Instance.new("Animation")
	animation.Name = "AttackUpperBody_" .. tostring(descriptor.clipId or "attack")
	animation.AnimationId = tostring(descriptor.animationId or "")
	local okLoad, trackOrError = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not okLoad then
		animation:Destroy()
		proxy:Destroy()
		return nil, "could not load source attack: " .. tostring(trackOrError)
	end

	local track = trackOrError :: AnimationTrack
	track.Looped = false
	track.Priority = Enum.AnimationPriority.Action
	pcall(function()
		track:Play(0, 0, 0)
	end)
	local deadline = os.clock() + math.max(0.1, tonumber(AttackConfig.UpperBodyAttackTrackReadySeconds) or 1)
	while track.Length <= 0.01 and os.clock() < deadline and (not stillValid or stillValid()) do
		RunService.Heartbeat:Wait()
	end
	if track.Length <= 0.01 then
		track:Destroy()
		animation:Destroy()
		proxy:Destroy()
		return nil, "source attack track did not become ready"
	end
	track:Stop(0)
	track.TimePosition = 0
	-- LoadAnimation can yield for the first attack. A respawn/death during
	-- loading must not steal a newer character's active composition.
	if stillValid and not stillValid() then
		track:Destroy()
		animation:Destroy()
		proxy:Destroy()
		return nil, "attack preparation cancelled during animation load"
	end

	destroyProxy()
	active = true
	activeCharacter = character
	targetBridge = bridge
	targetHost = host
	sourceProxy = proxy
	sourceBridge = proxyBridge
	sourceHost = proxyHost
	sourceAnimation = animation
	sourceTrack = track
	upperPairs = pairs
	-- Authored metadata describes combat-event fractions; it is not necessarily
	-- the same length reported by Roblox for the published AnimationTrack.
	-- Match the *loaded* source clip to the fixed authoritative attack interval.
	-- Otherwise the terminal-pose guard can hold a finished clip for ~1s.
	local actualPlaybackSpeed = math.max(0.01, tonumber(playbackSpeed) or 1)
	if typeof(playbackDuration) == "number" and playbackDuration > 0.001 then
		actualPlaybackSpeed = math.max(0.01, track.Length / playbackDuration)
	end
	sourcePlaybackSpeed = actualPlaybackSpeed
	sourcePoseFrozen = false
	blendStartedAt = os.clock()
	exitBlendStartedAt = 0
	exitBlendRequested = false

	track:Play(0, 1, sourcePlaybackSpeed)
	pcall(function()
		track.TimePosition = 0
	end)
	PlayerPosePipeline.Register(AttackUpperBodyComposer, holdPose, composePose)
	PlayerPosePipeline.Start(localComposer)
	return track, nil, sourcePlaybackSpeed
end

-- Observer catch-up: seek exactly once on accepted start or bounce; no per-frame network correction.
function AttackUpperBodyComposer.SeekPhase(phase: number, speed: number): boolean
	if not active or not sourceTrack then return false end
	sourceTrack.TimePosition = math.clamp(phase, 0, 0.9999) * sourceTrack.Length
	return AttackUpperBodyComposer.SetPlaybackSpeed(speed)
end

function AttackUpperBodyComposer.IsNative(): boolean
    return native ~= nil
end

function AttackUpperBodyComposer.ObserveNative(character, plan, observed): boolean
    if isLocalOwner then return false end
    if native and not native.owner then native:UpdateObservation(observed); return true end
    local visual = character:FindFirstChild("Visual")
    local bridge = visual and CharacterUpperBodyRig.ResolveBridge(visual)
    local host = bridge and nearestBasePart(bridge)
    if not bridge or not host then return false end
    destroyProxy()
    native = NativePlayerLower.Observe(plan, bridge, host, observed)
    active, activeCharacter = true, character
    targetBridge, targetHost = bridge, host
    PlayerPosePipeline.Register(AttackUpperBodyComposer, holdPose, composePose)
    PlayerPosePipeline.Start(localComposer)
    return true
end

function AttackUpperBodyComposer.End()
    destroyProxy()
end

-- The combat clock may finish between animation evaluation and rendering.
-- Request release, never stop native tracks from a timer or PreSimulation.
-- Keep the validated base until Animator has evaluated the zero-weight frame.
function AttackUpperBodyComposer.Finish(onReleased): boolean
    if native and native.owner then
        if not nativeFinishCallback then
            AttackUpperBodyComposer.BeginExitBlend()
            native.context.finishing = true
            nativeFinishCallback = onReleased
            nativeFinishDeadline = os.clock() + math.max(0.15, AttackUpperBodyComposer.GetExitBlendSeconds() + 0.05)
        end
        return true
    end
    destroyProxy()
    return false
end

holdPose = function(deltaTime: number)
	local track = sourceTrack
    if native then
        if not native.owner then return end
        local now = os.clock()
        if nativeFinishCallback and (nativeZeroEvaluated or now >= nativeFinishDeadline) then
            local released = nativeFinishCallback
            if not nativeZeroEvaluated then
                warn("[M698][native-player-lower] exit zero evaluation timeout")
            end
            -- Stop BEFORE the next Animator evaluation. No capture/replay of
            -- a previous attack orientation and no second aim handoff.
            destroyProxy()
            released()
            return
        end
        if not exitBlendRequested and native.context.getEndAt
            and now >= native.context.getEndAt() - AttackUpperBodyComposer.GetExitBlendSeconds() then
            AttackUpperBodyComposer.BeginExitBlend()
        end
        local weight, exitComplete = blendWeight(now)
        nativeZeroRequested = exitComplete
        native:Before(weight, exitComplete)
    end
	if not active or not track or sourcePoseFrozen then return end
    if sourcePlaybackSpeed <= 0 then
        -- Prevent native reverse playback from auto-stopping before the
        -- bounce timer begins the exit. Legacy local bounce is unchanged.
        if (not isLocalOwner or native ~= nil) and sourcePlaybackSpeed < 0
            and track.TimePosition <= math.max(1/240, deltaTime * -sourcePlaybackSpeed * 1.25) then
            track.TimePosition = 0
            track:AdjustSpeed(0)
            sourcePoseFrozen = true
        end
        return
    end
	local length = tonumber(track.Length) or 0
	if length <= 0.05 then
		return
	end
	local terminalLead = math.max(1 / 240, tonumber(AttackConfig.UpperBodyAttackTerminalLeadSeconds) or (1 / 120))
	local terminalTime = math.max(0, length - terminalLead)
	local projectedStep = math.max(1 / 240, math.max(0, deltaTime) * sourcePlaybackSpeed * 1.25)
	if track.TimePosition + projectedStep >= terminalTime then
		if track.TimePosition < terminalTime then
			track.TimePosition = terminalTime
		end
		track:AdjustSpeed(0)
		sourcePoseFrozen = true
	end
end

composePose = function(deltaTime: number)
	if not active then
		return
	end
	local currentCharacter = activeCharacter
    if native then
        if not currentCharacter or not currentCharacter.Parent then destroyProxy(); return end
        local zeroEvaluated = native.owner and nativeZeroRequested
            and (not native.attack.IsPlaying or native.attack.WeightCurrent <= 0.0001)
        if not zeroEvaluated then native:Correct() end
        -- At weight zero the validated Lower equals the native base. Aim is
        -- still the final procedural owner, with its independent continuous return.
        -- Latch only an actually evaluated zero, not the wall-clock deadline.
        if zeroEvaluated then nativeZeroEvaluated = true end
        return
    end
	local target = targetBridge
	local targetRoot = targetHost
	local source = sourceBridge
	local sourceRoot = sourceHost
	if not currentCharacter or not currentCharacter.Parent
		or not target or not target.Parent
		or not targetRoot or not targetRoot.Parent
		or not source or not source.Parent
		or not sourceRoot or not sourceRoot.Parent
	then
		destroyProxy()
		return
	end

	-- Animator has already evaluated the visible lower-body combat stance for this
	-- frame. Save that upper-body pose before replacing only the bridge subtree.
	local baseBridgeTransform = target.Transform
	for _, pair in ipairs(upperPairs) do
		if pair.target.Parent and pair.source.Parent then
			pair.baseTransform = pair.target.Transform
		end
	end

	-- Map the attack bridge orientation from the invisible source rig into the
	-- visible rig while preserving the lower-body driven parent chain.
	target.Transform = source.Transform
	local parentWorld = parentWorldCFrame(target)
	if not parentWorld then
		target.Transform = baseBridgeTransform
		return
	end
	local sourceArmature = sourceRoot.CFrame:ToObjectSpace(source.TransformedWorldCFrame)
	local mappedAttackWorld = targetRoot.CFrame * sourceArmature
	local currentWorld = target.TransformedWorldCFrame
	local desiredWorld = CFrame.new(currentWorld.Position) * mappedAttackWorld.Rotation
	local currentTransform = target.Transform
	local currentLocal = parentWorld:ToObjectSpace(currentWorld)
	local effectiveBase = currentLocal * currentTransform:Inverse()
	local desiredLocal = parentWorld:ToObjectSpace(desiredWorld)
	local attackBridgeTransform = effectiveBase:Inverse() * desiredLocal

	local weight, exitComplete = blendWeight(os.clock())
	target.Transform = baseBridgeTransform:Lerp(attackBridgeTransform, weight)
	for _, pair in ipairs(upperPairs) do
		if pair.target.Parent and pair.source.Parent and pair.baseTransform then
			pair.target.Transform = pair.baseTransform:Lerp(pair.source.Transform, weight)
		end
	end

	-- The scheduler applies local Aim after all composers finish.

	if exitComplete then
		destroyProxy()
	end
end

-- Diagnostic reader only; never loads tracks or scans the rig.
function AttackUpperBodyComposer.GetTraceState()
    return active, native and native.attack or sourceTrack,
        native and native.base, native and native.lower, native and native.weight,
        native and native.misses, nativeZeroRequested, nativeZeroEvaluated,
        native and native.entry and native.entry.row.assetId
end

function AttackUpperBodyComposer.Start()
    PlayerPosePipeline.Start(localComposer)
end

return AttackUpperBodyComposer
end

localComposer = newComposer(true)
function localComposer.NewObserver()
    return newComposer(false)
end
return localComposer
