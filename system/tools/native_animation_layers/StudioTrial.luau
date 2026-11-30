-- Run only from the Studio CLIENT Command Bar during Play. Disposable local
-- rig; no source assets, combat state, registered IDs or live tracks are changed.
local RunService = game:GetService("RunService")
assert(RunService:IsStudio() and RunService:IsClient() and RunService:IsRunning(),
    "M683 requires Studio Play / Client Command Bar")
local HttpService = game:GetService("HttpService")
local provider = game:GetService("AnimationClipProvider")
local player = game:GetService("Players").LocalPlayer
local trialName = "__Game1M683NativeLayerTrial"
assert(not workspace:FindFirstChild(trialName), "M683 trial already running; stop Play to reset")
local folder = Instance.new("Folder")
folder.Name = trialName
folder.Parent = workspace

local function sourceVisual(profile)
    if profile.identity == "human_male" then
        local character = player.Character
        assert(character and character:GetAttribute("CharacterArchetype") == profile.identity,
            "enter the world as Human Male")
        local visual = character:FindFirstChild("Visual")
        assert(visual and visual:IsA("Model"), "character Visual not ready")
        return visual
    end
    local monsters = workspace:FindFirstChild("Monsters")
    assert(monsters, "Monsters folder not ready")
    local nearest, best = nil, math.huge
    for _, model in ipairs(monsters:GetChildren()) do
        local visual = model:FindFirstChild("ImportedRig")
        if model:GetAttribute("MonsterSlug") == profile.identity and visual and visual:IsA("Model")
            and visual:FindFirstChildWhichIsA("Bone", true) then
            local distance = (visual:GetPivot().Position - workspace.CurrentCamera.CFrame.Position).Magnitude
            if distance < best then nearest, best = visual, distance end
        end
    end
    assert(nearest, "approach a FULL Gremlin (no dummy); then rerun")
    return nearest
end

local function fetchSequence(assetId)
    -- Same published KeyframeSequence contract as StudioTimelinePreview.
    local last = "no response"
    for attempt = 1, 5 do
        local ok, clip = pcall(function()
            return provider:GetAnimationClipAsync("rbxassetid://" .. assetId)
        end)
        if ok and clip then
            if not clip:IsA("KeyframeSequence") then
                local kind = clip.ClassName
                clip:Destroy()
                error("unsupported clip format: " .. kind)
            end
            local duration = 0
            for _, key in ipairs(clip:GetKeyframes()) do duration = math.max(duration, key.Time) end
            if duration > 0 and clip:FindFirstChildWhichIsA("Pose", true) then
                clip.Parent = folder
                return clip
            end
            clip:Destroy()
            last = "empty sequence"
        else
            last = tostring(clip)
        end
        if attempt < 5 then task.wait(0.4) end
    end
    error("could not fetch " .. assetId .. ": " .. last)
end

local function cloneVisual(source)
    local old = source.Archivable
    source.Archivable = true
    local ok, rig = pcall(function() return source:Clone() end)
    source.Archivable = old
    assert(ok and rig, "could not clone visual: " .. tostring(rig))
    -- Strip scripts before parenting to Workspace.
    rig.Name = "TrialVisual"
    for _, item in ipairs(rig:GetDescendants()) do
        if item:IsA("BaseScript") or item:IsA("AnimationController") or item:IsA("Animator")
            or item:IsA("Constraint") or item:IsA("JointInstance") or item:IsA("Sound") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item.Anchored = true
            item.CanCollide = false
            item.CanTouch = false
            item.CanQuery = false
            item.CastShadow = false
        elseif item:IsA("Bone") then
            item.Transform = CFrame.identity
        elseif item:IsA("ParticleEmitter") or item:IsA("Trail") or item:IsA("Beam")
            or item:IsA("Light") then
            item.Enabled = false
        end
    end
    rig.Parent = folder
    -- Only the disposable clone moves. It is visible next to the source rig.
    rig:PivotTo(source:GetPivot() * CFrame.new(7, 0, 0))
    local host = Instance.new("AnimationController")
    host.Parent = rig
    local animator = Instance.new("Animator")
    animator.Parent = host
    return rig, animator
end

local function verifiedBones(rig, profile)
    local bones = {}
    for _, bone in ipairs(rig:GetDescendants()) do
        if bone:IsA("Bone") and profile.parents[bone.Name] ~= nil then
            assert(not bones[bone.Name], "duplicate live bone: " .. bone.Name)
            bones[bone.Name] = bone
        end
    end
    local parents = table.clone(profile.parents)
    for name, expected in pairs(profile.parents) do
        local bone = bones[name]
        assert(bone, "live rig missing authored bone: " .. name)
        local parent = bone.Parent
        local actual = ""
        if parent and parent:IsA("Bone") then
            if profile.parents[parent.Name] ~= nil and bones[parent.Name] == parent then
                actual = parent.Name
            else
                -- MonsterRigBuilder materializes a native synthetic RootBone.
                assert(expected == "" and parent.Name == "RootBone" and parent.Parent:IsA("BasePart"),
                    "unregistered live parent: " .. name .. " / " .. parent.Name)
                assert(not bones.RootBone or bones.RootBone == parent, "ambiguous live RootBone")
                bones.RootBone = parent
                parents.RootBone = ""
                parents[name] = "RootBone"
            end
        end
        assert(actual == expected, "live parent mismatch: " .. name)
    end
    return bones, parents
end

local function loadTrack(animator, name, sequence, priority)
    local animation = Instance.new("Animation")
    animation.Name = name
    animation.AnimationId = provider:RegisterAnimationClip(sequence)
    animation.Parent = folder
    local track = animator:LoadAnimation(animation)
    track.Priority = priority
    track.Looped = true -- phase sampling only; production Loop remains untouched
    track:Play(0, 1, 0)
    local deadline = os.clock() + 8
    while track.Length <= 0 and os.clock() < deadline do RunService.Heartbeat:Wait() end
    assert(track.Length > 0, "track did not load: " .. name)
    track:Stop(0)
    return track
end

local function distance(a, b)
    local delta = a:ToObjectSpace(b)
    local _, angle = delta:ToAxisAngle()
    return delta.Position.Magnitude, math.deg(math.abs(angle))
end
local function bump(report, key, a, b)
    local studs, degrees = distance(a, b)
    report[key .. "Studs"] = math.max(report[key .. "Studs"] or 0, studs)
    report[key .. "Degrees"] = math.max(report[key .. "Degrees"] or 0, degrees)
end

local function runTrial(profile)
    local source = sourceVisual(profile)
    local rig, animator = cloneVisual(source)
    local bones, parents = verifiedBones(rig, profile)
    for _, node in ipairs(source:GetDescendants()) do
        assert(not ((node:IsA("Bone") or node:IsA("Motor6D")) and node.Name == profile.sourceCarrier),
            "registered armature is a live animation target: " .. profile.sourceCarrier)
    end
    local upper = {}
    for _, name in ipairs(profile.upper) do upper[name] = true end
    local attack = fetchSequence(profile.attack.assetId)
    local run = fetchSequence(profile.run.assetId)
    local masked, compiled = Compiler.UpperBody(attack, parents, upper, Enum.AnimationPriority.Action2, profile.sourceCarrier, false)
    masked.Parent = folder
    local tracks = {
        base = loadTrack(animator, "Run", run, Enum.AnimationPriority.Movement),
        full = loadTrack(animator, "FullAttack", attack, Enum.AnimationPriority.Action2),
        layer = loadTrack(animator, "UpperAttack", masked, Enum.AnimationPriority.Action2),
    }
    assert(math.abs(tracks.full.Length - tracks.layer.Length) < 0.001, "masked duration differs")
    local function sample(active, basePhase, attackPhase)
        for _, track in pairs(tracks) do track:Stop(0) end
        RunService.Heartbeat:Wait()
        for _, bone in pairs(bones) do bone.Transform = CFrame.identity end
        for _, name in ipairs(active) do
            local track = tracks[name]
            track:Play(0, 1, 0)
            track.TimePosition = track.Length * (name == "base" and basePhase or attackPhase)
        end
        -- Sample after native Animator evaluation, not before it.
        RunService.Heartbeat:Wait()
        RunService.Heartbeat:Wait()
        local localPose, worldPose = {}, {}
        local pivot = rig:GetPivot()
        for name, bone in pairs(bones) do
            localPose[name] = bone.Transform
            worldPose[name] = pivot:ToObjectSpace(bone.TransformedWorldCFrame)
        end
        for _, name in ipairs(active) do
            assert(tracks[name].IsPlaying and tracks[name].WeightCurrent >= 0.99, "track not contributing: " .. name)
        end
        return localPose, worldPose
    end
    local report = {identity = profile.identity, attackId = profile.attack.assetId, runId = profile.run.assetId,
        bridge = profile.bridge, frames = compiled.frames, kept = compiled.kept, removed = compiled.removed,
        structural = compiled.structural, sourceCarrier = profile.sourceCarrier, carrierKeys = compiled.carrierKeys,
        carrierActiveKeys = compiled.carrierActiveKeys, carrierNonIdentityKeys = compiled.carrierNonIdentityKeys, samplePairs = 0, maskedLength = tracks.layer.Length,
        untouchedStuds = 0, untouchedDegrees = 0, upperStuds = 0, upperDegrees = 0,
        bridgeWorldStuds = 0, bridgeWorldDegrees = 0, legWorldStuds = 0, legWorldDegrees = 0,
        baseMotionDegrees = 0, attackMotionDegrees = 0}
    local firstBase, firstAttack
    for _, basePhase in ipairs({0.15, 0.45, 0.75}) do
        for _, attackPhase in ipairs({0.15, 0.45, 0.75}) do
            local base, baseWorld = sample({"base"}, basePhase, attackPhase)
            local full, fullWorld = sample({"full"}, basePhase, attackPhase)
            local combined, combinedWorld = sample({"base", "layer"}, basePhase, attackPhase)
            firstBase, firstAttack = firstBase or base, firstAttack or full
            for name in pairs(bones) do
                if compiled.active[name] then
                    bump(report, "upper", full[name], combined[name])
                    bump(report, "attackMotion", firstAttack[name], full[name])
                else
                    bump(report, "untouched", base[name], combined[name])
                    if not upper[name] then
                        bump(report, "legWorld", baseWorld[name], combinedWorld[name])
                        bump(report, "baseMotion", firstBase[name], base[name])
                    end
                end
            end
            bump(report, "bridgeWorld", fullWorld[profile.bridge], combinedWorld[profile.bridge])
            report.samplePairs = report.samplePairs + 1
        end
    end
    -- Passing local channels alone is NOT old-composer equivalence. The old
    -- player bridge compensates world rotation; MNPC align legs to travel yaw.
    report.localChannelsPass = report.untouchedStuds <= 0.005 and report.untouchedDegrees <= 0.5
        and report.upperStuds <= 0.005 and report.upperDegrees <= 0.5
        and report.baseMotionDegrees > 1 and report.attackMotionDegrees > 1
    print("[M683][native-layer] " .. HttpService:JSONEncode(report))
    for _, track in pairs(tracks) do track:Stop(0); track:Destroy() end
    rig:Destroy()
    attack:Destroy()
    run:Destroy()
    masked:Destroy()
end

for _, profile in ipairs(profiles) do
    local ok, reason = xpcall(function() runTrial(profile) end, debug.traceback)
    if not ok then warn("[M683][native-layer] BLOCKED " .. profile.identity .. ": " .. tostring(reason)) end
    -- A failed actor must not leave an Animator or clip alive into the next test.
    folder:ClearAllChildren()
end
folder:Destroy()
print("[M683][native-layer] finished; no Runtime or publication changes")
