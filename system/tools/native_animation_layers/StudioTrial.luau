-- Studio Edit only. Native Animator stepping on disposable registered rigs.
local Trial = {}
local RunService = game:GetService("RunService")
local provider = game:GetService("AnimationClipProvider")
local Compiler = require(script.Parent.NativeLayerCompiler)
local ActorTrial = require(script.Parent.NativeLayerActorTrial)
local FaceTrial = require(script.Parent.NativeLayerFaceTrial)

local function prepareRig(rig, profile)
    for _, item in ipairs(rig:GetDescendants()) do
        assert(not ((item:IsA("Bone") or item:IsA("Motor6D")) and (item.Name == profile.sourceCarrier or item.Name == profile.runCarrier)), "registered armature is a live animation target: " .. item.Name)
    end
    for _, item in ipairs(rig:GetDescendants()) do
        if item:IsA("LuaSourceContainer") or item:IsA("AnimationController") or item:IsA("Animator")
            or item:IsA("Constraint") or item:IsA("JointInstance") or item:IsA("Sound") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item.Anchored = true
            item.CanCollide = false
            item.CanTouch = false
            item.CanQuery = false
            item.CastShadow = false
            item.Transparency = 1
        elseif item:IsA("Bone") then
            item.Transform = CFrame.identity
        elseif item:IsA("ParticleEmitter") or item:IsA("Trail") or item:IsA("Beam") or item:IsA("Light") then
            item.Enabled = false
        end
    end
    rig:PivotTo(CFrame.identity)
    local host = Instance.new("AnimationController")
    host.Parent = rig
    local animator = Instance.new("Animator")
    animator.Parent = host
    return animator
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

local function loadTrack(folder, animator, name, sequence, priority, cloudId)
    local animation = Instance.new("Animation")
    animation.Name = name
    animation.AnimationId = if cloudId then "rbxassetid://" .. cloudId else provider:RegisterAnimationClip(sequence)
    animation.Parent = folder
    local track = animator:LoadAnimation(animation)
    track.Priority = priority
    track.Looped = true -- phase sampling only; production Loop remains untouched
    track:Play(0, 1, 0)
    local deadline = os.clock() + 8
    while track.Length <= 0 and os.clock() < deadline do
        animator:StepAnimations(1 / 240)
        task.wait()
    end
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

local function runTrial(folder, profile, sourceVisual, fetchSequence, stage, actorPolicy, stageCandidate)
    stage("fetch attack")
    local attack = fetchSequence(profile.attack.assetId)
    attack.Parent = folder
    stage("fetch " .. profile.locomotionSlot)
    local run = fetchSequence(profile.run.assetId)
    run.Parent = folder
    stage("build rig")
    local rig = sourceVisual(profile)
    local ok, animator = pcall(prepareRig, rig, profile)
    if not ok then rig:Destroy(); error(animator, 0) end
    rig.Parent = folder
    local bones, liveParents = verifiedBones(rig, profile)
    assert(profile.identity ~= "gremlin" or bones.RootBone, "Gremlin FULL rig missing runtime RootBone")
    local upper = {}
    for _, name in ipairs(profile.upper) do upper[name] = true end
    stage("compile")
    local function rootDiagnostics(sequence)
        local roots = {}
        for _, frame in ipairs(sequence:GetKeyframes()) do
            for _, pose in ipairs(frame:GetChildren()) do
                if pose:IsA("Pose") and liveParents[pose.Name] and liveParents[pose.Name] ~= "" then
                    local row = roots[pose.Name] or {expected = liveParents[pose.Name], keys = 0, active = 0, nonIdentity = 0, children = 0}
                    roots[pose.Name] = row
                    row.keys += 1
                    if pose.Weight > 0 then row.active += 1 end
                    if pose.CFrame ~= CFrame.identity then row.nonIdentity += 1 end
                    row.children = math.max(row.children, #pose:GetChildren())
                end
            end
        end
        return game:GetService("HttpService"):JSONEncode(roots)
    end
    local compileOK, masked, compiled = pcall(function()
        return Compiler.UpperBody(attack, liveParents, upper, Enum.AnimationPriority.Action2, profile.sourceCarrier, false)
    end)
    local normalizedAttack, topologyError
    if not compileOK then
        topologyError = tostring(masked) .. " | detached roots=" .. rootDiagnostics(attack)
        if not FaceTrial.IsKnownSource(profile) then error(topologyError, 0) end
        -- Diagnostic candidate only: never change the registered source or
        -- silently permit detached poses in the production compiler.
        stage("diagnose detached face source")
        normalizedAttack = FaceTrial.Normalize(attack, liveParents)
        normalizedAttack.Parent = folder
        masked, compiled = Compiler.UpperBody(normalizedAttack, liveParents, upper, Enum.AnimationPriority.Action2, profile.sourceCarrier, false)
    end
    masked.Parent = folder
    stage("native tracks")
    local tracks = {
        base = loadTrack(folder, animator, "Run", run, Enum.AnimationPriority.Movement),
        full = loadTrack(folder, animator, "FullAttack", attack, Enum.AnimationPriority.Action2),
        layer = loadTrack(folder, animator, "UpperAttack", masked, Enum.AnimationPriority.Action2, if profile.kind == "character" then profile.publishedLayerId else nil),
    }
    assert(math.abs(tracks.full.Length - tracks.layer.Length) < 0.001, "masked duration differs")
    if normalizedAttack then
        tracks.normalized = loadTrack(folder, animator, "NormalizedSourceDiagnostic", normalizedAttack, Enum.AnimationPriority.Action2)
        assert(math.abs(tracks.full.Length - tracks.normalized.Length) < 0.001, "normalized duration differs")
    end
    local function verifyPublished(source, priority, assetId)
        stage("check published markers and keyframe duration")
        local published = fetchSequence(assetId)
        published.Parent = folder
        local function markers(sequence)
            local list = {}
            for _, frame in ipairs(sequence:GetKeyframes()) do
                for _, marker in ipairs(frame:GetMarkers()) do
                    table.insert(list, string.format("%.5f", frame.Time) .. "|" .. marker.Name .. "|" .. marker.Value)
                end
            end
            table.sort(list)
            return table.concat(list, "\n")
        end
        assert(markers(source) == markers(published), "published markers differ")
        assert(published.Priority == priority and published.Loop == source.Loop, "published priority or loop differs")
        published:Destroy()
    end
    if profile.publishedLayerId and profile.kind == "character" then
        verifyPublished(attack, Enum.AnimationPriority.Action2, profile.publishedLayerId)
    end
    local bridge = assert(bones[profile.bridge], "missing bridge")
    local host = assert(bridge:FindFirstAncestorWhichIsA("BasePart"), "bridge host missing")
    local function sample(active, basePhase, attackPhase, lowerWeight)
        for _, track in pairs(tracks) do track:Stop(0) end
        animator:StepAnimations(1 / 240)
        for _, bone in pairs(bones) do bone.Transform = CFrame.identity end
        for _, name in ipairs(active) do
            local track = tracks[name]
            track:Play(0, if name == "lower" then lowerWeight else 1, 0)
            track.TimePosition = track.Length * ((name == "base" or name == "lower") and basePhase or attackPhase)
        end
        -- Sample after native Animator evaluation, not before it.
        animator:StepAnimations(1 / 240)
        animator:StepAnimations(1 / 240)
        local localPose, worldPose = {}, {}
        local pivot = rig:GetPivot()
        for name, bone in pairs(bones) do
            localPose[name] = bone.Transform
            worldPose[name] = pivot:ToObjectSpace(bone.TransformedWorldCFrame)
        end
        for _, name in ipairs(active) do
            assert(tracks[name].IsPlaying and math.abs(tracks[name].WeightCurrent - (if name == "lower" then lowerWeight else 1)) <= 0.01, "track not contributing: " .. name)
        end
        return localPose, worldPose, host.CFrame:ToObjectSpace(bridge.TransformedWorldCFrame).Rotation
    end
    local report = {identity = profile.identity, attackId = profile.attack.assetId, runId = profile.run.assetId,
        publishedLayerId = profile.publishedLayerId, bridge = profile.bridge, frames = compiled.frames, kept = compiled.kept, removed = compiled.removed,
        structural = compiled.structural, sourceCarrier = profile.sourceCarrier, carrierKeys = compiled.carrierKeys,
        carrierActiveKeys = compiled.carrierActiveKeys, carrierNonIdentityKeys = compiled.carrierNonIdentityKeys, samplePairs = 0, maskedLength = tracks.layer.Length,
        untouchedStuds = 0, untouchedDegrees = 0, upperStuds = 0, upperDegrees = 0,
        bridgeWorldStuds = 0, bridgeWorldDegrees = 0, legWorldStuds = 0, legWorldDegrees = 0,
        baseMotionDegrees = 0, attackMotionDegrees = 0}
    -- Authoring-only reference curve. A runtime candidate would store this
    -- rotation curve with the derived asset, never evaluate a second rig.
    -- Keep original local-channel checks independent of this experiment.
    local curve, intervals
    local phases = {0.137, 0.463, 0.817}
    for i = 0, 31 do table.insert(phases, (i + 0.371) / 32) end
    if normalizedAttack then
        stage("compare original and normalized native face source")
        local face = {samples = 0, originalVsNormalizedStuds = 0, originalVsNormalizedDegrees = 0,
            controls = {}, sourceRepairRequired = true}
        for _, phase in ipairs(phases) do
            local original = sample({"full"}, 0, phase)
            local normalized = sample({"normalized"}, 0, phase)
            for name in pairs(bones) do
                bump(face, "originalVsNormalized", original[name], normalized[name])
            end
            for name in pairs(FaceTrial.Controls) do
                local control = face.controls[name] or {}
                face.controls[name] = control
                bump(control, "original", CFrame.identity, original[name])
                bump(control, "normalized", CFrame.identity, normalized[name])
                bump(control, "difference", original[name], normalized[name])
            end
            face.samples += 1
        end
        face.pass = face.originalVsNormalizedStuds <= 0.005 and face.originalVsNormalizedDegrees <= 0.5
        report.faceTopology = face
        report.error = topologyError
        report.stage = "source topology"
    end
    local function interpolateBridge(phase)
        local scaled = phase * intervals
        local index = math.min(math.floor(scaled), intervals - 1)
        return curve[index + 1]:Lerp(curve[index + 2], scaled - index).Rotation
    end
    if profile.kind == "character" then
        stage("validate adaptive bridge orientation curve")
        local references = {}
        for _, phase in ipairs(phases) do
            local _, _, rotation = sample({"full"}, 0, phase)
            references[phase] = rotation
        end
        report.bridgeCurveTrials = {}
        report.bridgeCurveValidationPhases = #phases
        for _, hz in ipairs({60, 120, 240, 480}) do
            local candidateIntervals = math.ceil(tracks.full.Length * hz)
            if candidateIntervals > 1200 then break end
            assert(candidateIntervals > 0, "invalid bridge curve duration")
            intervals = candidateIntervals
            curve = {}
            for i = 0, intervals do
                local _, _, rotation = sample({"full"}, 0, math.min(i / intervals, 0.999999))
                curve[i + 1] = rotation
            end
            local errors = {hz = hz, samples = #curve, rotationDegrees = 0}
            for _, phase in ipairs(phases) do
                bump(errors, "rotation", references[phase], interpolateBridge(phase))
            end
            table.insert(report.bridgeCurveTrials, errors)
            report.bridgeCurveHz = hz
            report.bridgeCurveSamples = #curve
            report.bridgeCurveDegrees = errors.rotationDegrees
            if errors.rotationDegrees <= 0.1 then break end
        end
        assert(curve, "bridge curve exceeds trial budget")
        report.bridgeCurvePass = report.bridgeCurveDegrees <= 0.1
        report.correctedBridgeDegrees = 0
        report.correctedBridgePositionStuds = 0
        report.correctedLegDegrees = 0
        report.correctedLegStuds = 0
    end
    local function correctBridge(phase)
        local rotation = interpolateBridge(phase)
        local parent = bridge.Parent
        local parentWorld = if parent:IsA("Bone") then parent.TransformedWorldCFrame else parent.CFrame
        local currentWorld = bridge.TransformedWorldCFrame
        local currentLocal = parentWorld:ToObjectSpace(currentWorld)
        local effectiveBase = currentLocal * bridge.Transform:Inverse()
        local desiredWorld = CFrame.new(currentWorld.Position) * (host.CFrame * rotation).Rotation
        bridge.Transform = effectiveBase:Inverse() * parentWorld:ToObjectSpace(desiredWorld)
    end
    local attackPhases = if profile.publishedLayerId and profile.kind == "character" then phases else {0.137, 0.463, 0.817}
    stage("sample " .. tostring(3 * #attackPhases) .. " phase pairs")
    local firstBase, firstAttack
    for _, basePhase in ipairs({0.15, 0.45, 0.75}) do
        -- Non-grid phases exercise interpolation rather than just baked keys.
        for _, attackPhase in ipairs(attackPhases) do
            local base, baseWorld = sample({"base"}, basePhase, attackPhase)
            local full, fullWorld, fullRotation = sample({"full"}, basePhase, attackPhase)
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
            if curve then
                correctBridge(attackPhase)
                local corrected = host.CFrame:ToObjectSpace(bridge.TransformedWorldCFrame).Rotation
                bump(report, "correctedBridge", fullRotation, corrected)
                local pivot = rig:GetPivot()
                local correctedWorld = pivot:ToObjectSpace(bridge.TransformedWorldCFrame)
                local positionError = (correctedWorld.Position - combinedWorld[profile.bridge].Position).Magnitude
                report.correctedBridgePositionStuds = math.max(report.correctedBridgePositionStuds, positionError)
                for name, bone in pairs(bones) do
                    if not upper[name] then
                        bump(report, "correctedLeg", combinedWorld[name], pivot:ToObjectSpace(bone.TransformedWorldCFrame))
                    end
                end
            end
            report.samplePairs = report.samplePairs + 1
        end
    end
    -- Passing local channels alone is NOT old-composer equivalence. The old
    -- player bridge compensates world rotation; MNPC align legs to travel yaw.
    report.localChannelsPass = report.untouchedStuds <= 0.005 and report.untouchedDegrees <= 0.5
        and report.upperStuds <= 0.005 and report.upperDegrees <= 0.5
        and report.baseMotionDegrees > 1 and report.attackMotionDegrees > 1
    if curve then
        report.bridgeCorrectionPass = report.bridgeCurvePass and report.correctedBridgeDegrees <= 0.5
            and report.correctedBridgePositionStuds <= 0.005
            and report.correctedLegDegrees <= 0.5 and report.correctedLegStuds <= 0.005
    end
    local actorArtifact
    if profile.kind ~= "character" then
        stage("native lower overlay / travel parity")
        report.actorParity, actorArtifact = ActorTrial.Run({folder = folder, rig = rig, animator = animator, bones = bones,
            parents = liveParents, profile = profile, run = run, tracks = tracks, sample = sample,
            loadTrack = loadTrack, bump = bump, policy = actorPolicy, verifyPublished = verifyPublished})
    end
    -- This diagnostic is not a canonical authoring repair. Keep the source
    -- blocked even if the proposed reparenting matches native evaluation.
    report.status = if normalizedAttack then "BLOCKED" elseif report.localChannelsPass then "LOCAL_PASS" else "LOCAL_FAIL"
    if stageCandidate and report.localChannelsPass then
        if normalizedAttack and report.faceTopology.pass and report.bridgeCorrectionPass then
            stageCandidate(profile, report, {role = "source_repair", sequence = normalizedAttack})
        elseif not normalizedAttack and profile.kind == "character" and report.bridgeCorrectionPass then
            stageCandidate(profile, report, {role = "player_upper", sequence = masked, mask = profile.upper,
                roots = {profile.bridge}, curve = curve, intervals = intervals, hz = report.bridgeCurveHz, duration = tracks.full.Length})
        elseif actorArtifact and report.actorParity.pass then
            stageCandidate(profile, report, actorArtifact)
        end
    end
    for _, track in pairs(tracks) do track:Stop(0); track:Destroy() end
    rig:Destroy()
    attack:Destroy()
    run:Destroy()
    masked:Destroy()
    if normalizedAttack then normalizedAttack:Destroy() end
    return report
end

function Trial.Run(profiles, sourceVisual, fetchSequence, progress, actorPolicy, stageCandidate)
    assert(RunService:IsStudio() and not RunService:IsRunning(), "Native Layers requires Studio Edit")
    local folder = Instance.new("Folder")
    folder.Name = "__Game1NativeLayerValidation"
    assert(not workspace:FindFirstChild(folder.Name), "Native Layer test already running")
    folder.Parent = workspace
    local reports = {}
    local ok, reason = xpcall(function()
        for _, profile in ipairs(profiles) do
            local stageName = "start"
            local function stage(name)
                stageName = name
                assert(not RunService:IsRunning(), "Play started during Edit validation")
                progress(profile.identity .. " / " .. profile.attack.clipId .. " / " .. profile.locomotionSlot, name)
            end
            local success, result
            if profile.coverageBlock then
                success, result = false, profile.coverageBlock
            else
                success, result = xpcall(function()
                    return runTrial(folder, profile, sourceVisual, fetchSequence, stage, actorPolicy, stageCandidate)
                end, debug.traceback)
            end
            local row = if success then result else {identity = profile.identity, status = "BLOCKED", stage = stageName, error = tostring(result)}
            row.bindingId = profile.bindingId
            row.attackClipId = profile.attack.clipId
            row.weaponSet = profile.weaponSet
            row.candidateKey = profile.candidateKey
            row.kind = profile.kind
            row.attackId = profile.attack.assetId
            row.publishedLayerId = profile.publishedLayerId
            row.runId = if profile.run then profile.run.assetId else nil
            row.locomotionSlot = profile.locomotionSlot
            if profile.coverageBlock then row.status = "MISSING_LOCOMOTION" end
            table.insert(reports, row)
            folder:ClearAllChildren()
        end
    end, debug.traceback)
    folder:Destroy()
    assert(ok, tostring(reason))
    return reports
end

return table.freeze(Trial)
