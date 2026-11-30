-- Edit-only parity experiment. Compare the existing MNPC full-attack owner
-- with a higher-priority sparse locomotion track on that same skeleton.
local Compiler = require(script.Parent.NativeLayerCompiler)
local ActorTrial = {}

function ActorTrial.Run(ctx)
    local visual = assert(ctx.rig:FindFirstChild("ImportedRig"), "missing ImportedRig")
    local skeleton = ctx.policy.Skeleton
    -- Resolve topology in the neutral pose, never from whichever attack/run
    -- sample happened to execute immediately before this trial.
    ctx.sample({}, 0, 0)
    local paths = skeleton.ResolveLowerBodyPaths(visual)
    local roots = skeleton.ResolveIndependentLowerBodyRoots(visual, paths)
    local pathMap = skeleton.BuildBonePathMap(visual)
    local mask = {}
    assert(#paths > 0 and #roots > 0, "missing legacy lower-body topology")
    for _, path in ipairs(paths) do
        local bone = assert(pathMap[path], "unknown legacy lower path")
        assert(ctx.bones[bone.Name] == bone, "ambiguous lower bone")
        mask[bone.Name] = true
    end
    local derived, compiled = Compiler.UpperBody(ctx.run, ctx.parents, mask,
        Enum.AnimationPriority.Action3, ctx.profile.runCarrier, false)
    derived.Parent = ctx.folder
    ctx.tracks.lower = ctx.loadTrack(ctx.folder, ctx.animator, "LowerRun", derived, Enum.AnimationPriority.Action3, ctx.profile.publishedLayerId)
    if ctx.profile.publishedLayerId then
        ctx.verifyPublished(ctx.run, Enum.AnimationPriority.Action3, ctx.profile.publishedLayerId)
    end
    assert(math.abs(ctx.tracks.lower.Length - ctx.tracks.base.Length) <= 0.001, "lower duration differs")
    local report = {lowerBones = #paths, independentRoots = #roots, kept = compiled.kept,
        samples = 0, localStuds = 0, localDegrees = 0, worldStuds = 0, worldDegrees = 0,
        uncorrectedWorldDegrees = 0, uncorrectedWorldStuds = 0}
    local function snapshot()
        local localPose, worldPose = {}, {}
        for name, bone in pairs(ctx.bones) do
            localPose[name] = bone.Transform
            worldPose[name] = ctx.rig:GetPivot():ToObjectSpace(bone.TransformedWorldCFrame)
        end
        return localPose, worldPose
    end
    local function suppressRoot()
        for _, bone in pairs(ctx.bones) do
            if bone:GetAttribute("Game1RuntimeAnimationRoot") == true or (bone.Name == "RootBone" and bone.Parent:IsA("BasePart")) then
                bone.Transform = bone.Transform.Rotation
            end
        end
    end
    local function relativeRoots()
        local result = {}
        local pivot = visual:GetPivot()
        for _, path in ipairs(roots) do
            result[path] = pivot:ToObjectSpace(pathMap[path].TransformedWorldCFrame).Rotation
        end
        return result
    end
    -- The uncorrected native overlay is compared against the legacy pose BEFORE
    -- travel alignment. It is not a substitute for the travel-aligned reference.
    -- First isolate curve error from native mixing and from alignment itself.
    local phases = {0.137, 0.463, 0.817}
    for i = 0, 31 do table.insert(phases, (i + 0.371) / 32) end
    local references = {}
    for _, phase in ipairs(phases) do
        ctx.sample({"base"}, phase, 0)
        references[phase] = relativeRoots()
    end
    local curve, intervals
    local function interpolate(path, phase)
        local scaled = phase * intervals
        local i = math.min(math.floor(scaled), intervals - 1)
        return curve[i + 1][path]:Lerp(curve[i + 2][path], scaled - i).Rotation
    end
    report.curveTrials = {}
    report.curveValidationPhases = #phases
    -- Use the smallest tested curve meeting the independent error budget.
    -- No extra Animator, and no curve evaluation on gameplay rigs in this patch.
    for _, hz in ipairs({60, 120, 240, 480}) do
        local candidateIntervals = math.ceil(ctx.tracks.base.Length * hz)
        if candidateIntervals > 1200 then break end
        assert(candidateIntervals > 0, "invalid lower curve duration")
        intervals = candidateIntervals
        curve = {}
        for i = 0, intervals do
            ctx.sample({"base"}, math.min(i / intervals, 0.999999), 0)
            curve[i + 1] = relativeRoots()
        end
        local errors = {hz = hz, samples = #curve, rotationDegrees = 0}
        for _, phase in ipairs(phases) do
            for _, path in ipairs(roots) do
                ctx.bump(errors, "rotation", references[phase][path], interpolate(path, phase))
            end
        end
        table.insert(report.curveTrials, errors)
        report.curveHz = hz
        report.curveSamples = #curve
        report.curveDegrees = errors.rotationDegrees
        if errors.rotationDegrees <= 0.1 then break end
    end
    assert(curve, "lower curve exceeds trial budget")
    report.curvePass = report.curveDegrees <= 0.1
    local function align(direction, weight, rootRotation)
        ctx.policy.LowerBody.AlignToMovement({weight = weight, lowerRootPaths = roots,
            root = {AssemblyLinearVelocity = direction * 13}, visualRootOffsetRotation = CFrame.identity,
            targetBones = pathMap, sampler = {GetBoneRelativeToPivot = function(_, path) return rootRotation(path) end}}, 1 / 60)
    end
    -- The reference calls the real current ActorLowerBodyPose with an offline
    -- run snapshot standing in for its sampler. No extra animator is required.
    local basePhases = if ctx.profile.publishedLayerId then phases else {0.137, 0.463, 0.817}
    for _, basePhase in ipairs(basePhases) do
        local base = ctx.sample({"base"}, basePhase, 0)
        local referenceRoots = relativeRoots()
        for _, attackPhase in ipairs({0.137, 0.463, 0.817}) do
            for _, weight in ipairs({0.5, 1}) do
                for _, yaw in ipairs({0, 90, 180}) do
                    local direction = CFrame.Angles(0, math.rad(yaw), 0).LookVector
                    ctx.sample({"full"}, basePhase, attackPhase)
                    suppressRoot()
                    for _, path in ipairs(paths) do
                        local bone = pathMap[path]
                        bone.Transform = bone.Transform:Lerp(base[bone.Name], weight)
                    end
                    local beforeLocal, beforeWorld = snapshot()
                    align(direction, weight, function(path) return referenceRoots[path] end)
                    local _, expected = snapshot()
                    ctx.sample({"full", "lower"}, basePhase, attackPhase, weight)
                    suppressRoot()
                    local actualLocal, actualWorld = snapshot()
                    for name in pairs(ctx.bones) do
                        ctx.bump(report, "local", beforeLocal[name], actualLocal[name])
                        ctx.bump(report, "uncorrectedWorld", beforeWorld[name], actualWorld[name])
                    end
                    for name in pairs(ctx.bones) do
                        ctx.bump(report, "travelEffect", beforeWorld[name], expected[name])
                        ctx.bump(report, "withoutTravel", expected[name], actualWorld[name])
                    end
                    -- Exact reference separates native mix precision from curve precision.
                    align(direction, weight, function(path) return referenceRoots[path] end)
                    local _, exact = snapshot()
                    for name in pairs(ctx.bones) do
                        ctx.bump(report, "exactWorld", expected[name], exact[name])
                    end
                    ctx.sample({"full", "lower"}, basePhase, attackPhase, weight)
                    suppressRoot()
                    align(direction, weight, function(path) return interpolate(path, basePhase) end)
                    local _, corrected = snapshot()
                    for name in pairs(ctx.bones) do
                        ctx.bump(report, "world", expected[name], corrected[name])
                    end
                    report.samples += 1
                end
            end
        end
    end
    report.pass = report.samples == #basePhases * 18 and report.localStuds <= 0.005 and report.localDegrees <= 0.5
        and report.exactWorldStuds <= 0.005 and report.exactWorldDegrees <= 0.5
        and report.travelEffectDegrees > 1 and report.curvePass
        and report.worldStuds <= 0.005 and report.worldDegrees <= 0.5
    -- The exact sequence and curve exercised by this trial, not a recompile.
    local sortedPaths = table.clone(paths)
    table.sort(sortedPaths)
    return report, {role = "actor_lower", sequence = derived, mask = sortedPaths, roots = roots,
        curve = curve, intervals = intervals, hz = report.curveHz, duration = ctx.tracks.base.Length}
end
return table.freeze(ActorTrial)
