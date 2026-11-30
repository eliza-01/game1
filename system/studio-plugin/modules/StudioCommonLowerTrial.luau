-- Player common Lower authoring and native cloud parity. No gameplay controllers.
local Trial = {}
local Provider = game:GetService("AnimationClipProvider")
local RunService = game:GetService("RunService")
local Compiler = require(script.Parent.NativeLayerCompiler)
local BridgePose = require(script.Parent.PlayerBridgePose)

local function bump(report, key, a, b)
    local d = a:ToObjectSpace(b)
    local _, angle = d:ToAxisAngle()
    local degrees, studs = math.deg(math.abs(angle)), d.Position.Magnitude
    report[key .. "Degrees"] = math.max(report[key .. "Degrees"] or 0, degrees)
    report[key .. "Studs"] = math.max(report[key .. "Studs"] or 0, studs)
    return degrees, studs
end

-- Keep the phase/weight of the largest error in each independent region.
-- Independent region diagnostics; never change the pose acceptance budgets.
local function worstSample(worst, key, name, degrees, studs, runPhase, attackPhase, weight)
    local score = math.max(degrees / 0.5, studs / 0.005)
    if not worst[key] or score > worst[key].score then
        worst[key] = {bone = name, degrees = degrees, studs = studs, score = score,
            runPhase = runPhase, attackPhase = attackPhase, weight = weight}
    end
end

-- Shortest-arc normalized quaternion blend measured in M694.
-- Compute it independently from the mixed Animator track.
local function relativeBlend(a, b, weight, normalized)
    local axis, angle = a.Rotation:ToObjectSpace(b.Rotation):ToAxisAngle()
    local theta = angle * weight
    if normalized then
        theta = 2 * math.atan2(weight * math.sin(angle / 2), 1 - weight + weight * math.cos(angle / 2))
    end
    return CFrame.new(a.Position:Lerp(b.Position, weight)) * a.Rotation * CFrame.fromAxisAngle(axis, theta)
end

function Trial.Run(profile, sourceVisual, fetch, accept)
    assert(RunService:IsStudio() and not RunService:IsRunning(), "Edit required")
    assert(profile.kind == "character" and (profile.locomotionSlot == "run" or profile.locomotionSlot == "walk" or profile.locomotionSlot == "combat_idle"), "unexpected common source")
    local folder = Instance.new("Folder")
    folder.Name = "__Game1NativeLayerValidation"
    assert(not workspace:FindFirstChild(folder.Name), "Native layer test already running")
    folder.Parent = workspace
    local ok, result = xpcall(function()
        local rig = sourceVisual(profile)
        rig.Parent = folder
        local bones, upper, lower = {}, {}, {}
        for _, name in ipairs(profile.upper) do upper[name] = true end
        for _, item in ipairs(rig:GetDescendants()) do
            if item:IsA("Bone") then
                assert(item.Name ~= profile.sourceCarrier and item.Name ~= profile.runCarrier, "active source carrier")
                item.Transform = CFrame.identity
                if profile.parents[item.Name] ~= nil then
                    assert(not bones[item.Name], "duplicate bone " .. item.Name)
                    bones[item.Name] = item
                end
            elseif item:IsA("BasePart") then
                item.Anchored, item.CanCollide, item.CanTouch, item.CanQuery = true, false, false, false
                item.Transparency, item.CastShadow = 1, false
            elseif item:IsA("LuaSourceContainer") or item:IsA("AnimationController") or item:IsA("Animator") or item:IsA("Constraint") or item:IsA("JointInstance") or item:IsA("Sound") then
                item:Destroy()
            elseif item:IsA("ParticleEmitter") or item:IsA("Trail") or item:IsA("Beam") or item:IsA("Light") then
                item.Enabled = false
            end
        end
        for name, expected in pairs(profile.parents) do
            local bone = assert(bones[name], "missing bone " .. name)
            local actual = if bone.Parent:IsA("Bone") then bone.Parent.Name else ""
            assert(actual == expected, "bone hierarchy mismatch " .. name)
            if not upper[name] then lower[name] = true end
        end
        rig:PivotTo(CFrame.identity)
        local controller = Instance.new("AnimationController", rig)
        local animator = Instance.new("Animator", controller)
        local attack, run = fetch(profile.attack.assetId), fetch(profile.run.assetId)
        attack.Parent, run.Parent = folder, folder
        local clip, compiled = Compiler.UpperBody(run, profile.parents, lower, Enum.AnimationPriority.Action3, profile.runCarrier, false)
        clip.Parent = folder
        for name in pairs(lower) do assert(compiled.active[name], "missing active lower channel " .. name) end
        local tracks = {}
        local function load(name, sequence, priority, cloudId)
            local animation = Instance.new("Animation", folder)
            animation.AnimationId = if cloudId then "rbxassetid://" .. cloudId else Provider:RegisterAnimationClip(sequence)
            local track = animator:LoadAnimation(animation)
            tracks[name] = track
            track.Priority, track.Looped = priority, true
            track:Play(0, 1, 0)
            local deadline = os.clock() + 8
            while track.Length <= 0 and os.clock() < deadline do
                animator:StepAnimations(1/240)
                task.wait()
            end
            assert(track.Length > 0, "track not loaded " .. name)
            track:Stop(0)
        end
        load("base", run, Enum.AnimationPriority.Movement)
        -- The common legs own movement during an attack; the existing equipped
        -- weapon loop still supplies the upper pose during entry/exit fades.
        local fadeSource = profile.weaponMovement or profile.run
        if fadeSource.assetId ~= profile.run.assetId then
            local fadeClip = fetch(fadeSource.assetId)
            fadeClip.Parent = folder
            load("fadeBase", fadeClip, Enum.AnimationPriority.Movement)
        end
        local fadeBase = if tracks.fadeBase then "fadeBase" else "base"
        load("attack", attack, Enum.AnimationPriority.Action2)
        if profile.publishedLayerId then
            local published = fetch(profile.publishedLayerId)
            published.Parent = folder
            local function markers(sequence)
                local rows = {}
                for _, frame in ipairs(sequence:GetKeyframes()) do
                    for _, marker in ipairs(frame:GetMarkers()) do
                        table.insert(rows, string.format("%.5f|%s|%s", frame.Time, marker.Name, marker.Value))
                    end
                end
                table.sort(rows)
                return table.concat(rows, "\n")
            end
            assert(markers(clip) == markers(published) and clip.Priority == published.Priority and clip.Loop == published.Loop, "published lower metadata differs")
        end
        load("lower", clip, Enum.AnimationPriority.Action3, profile.publishedLayerId)
        assert(math.abs(tracks.base.Length - tracks.lower.Length) < 0.001, "lower duration changed")
        local bridge = bones[profile.bridge]
        local host = assert(bridge:FindFirstAncestorWhichIsA("BasePart"), "bridge host missing")
        local function snapshot()
            local pose, world = {}, {}
            for name, bone in pairs(bones) do
                pose[name], world[name] = bone.Transform, rig:GetPivot():ToObjectSpace(bone.TransformedWorldCFrame)
            end
            return pose, world, host.CFrame:ToObjectSpace(bridge.TransformedWorldCFrame).Rotation
        end
        local function sample(names, runPhase, attackPhase, attackWeight)
            assert(not RunService:IsRunning(), "Play started")
            for _, track in pairs(tracks) do track:Stop(0) end
            animator:StepAnimations(1/240)
            for _, bone in pairs(bones) do bone.Transform = CFrame.identity end
            for _, name in ipairs(names) do
                local track = tracks[name]
                local weight = if name == "attack" then (attackWeight or 1) else 1
                track:Play(0, weight, 0)
                track.TimePosition = track.Length * (if name == "attack" then attackPhase else runPhase)
            end
            animator:StepAnimations(1/240)
            animator:StepAnimations(1/240)
            for _, name in ipairs(names) do
                local weight = if name == "attack" then (attackWeight or 1) else 1
                assert(tracks[name].IsPlaying and math.abs(tracks[name].WeightCurrent - weight) < 0.01, "inactive track " .. name)
            end
            return snapshot()
        end
        local function correct(rotation)
            local parent = bridge.Parent
            local parentWorld = if parent:IsA("Bone") then parent.TransformedWorldCFrame else parent.CFrame
            local world = bridge.TransformedWorldCFrame
            local effectiveBase = parentWorld:ToObjectSpace(world) * bridge.Transform:Inverse()
            bridge.Transform = effectiveBase:Inverse() * parentWorld:ToObjectSpace(CFrame.new(world.Position) * (host.CFrame * rotation).Rotation)
        end
        local report = {status = "LOWER_PILOT_FAIL", pairs = 0, attackId = profile.attack.assetId, runId = profile.run.assetId,
            mask = {}, correction = "baked attack bridge curve", speedTests = {}, migrationApproved = false,
            kind = profile.kind, identity = profile.identity, bindingId = profile.bindingId, candidateKey = profile.candidateKey,
            locomotionSlot = profile.locomotionSlot, attackClipId = profile.attack.clipId, publishedLayerId = profile.publishedLayerId,
            lowerDuration = tracks.lower.Length, attackDuration = tracks.attack.Length}
        for name in pairs(lower) do table.insert(report.mask, name) end
        table.sort(report.mask)
        local curve, intervals
        local function interpolate(phase)
            return BridgePose.Sample(curve, intervals, phase)
        end
        local references, phases = {}, {}
        for i = 0, 34 do
            local phase = (i + 0.371) / 35
            table.insert(phases, phase)
            local _, _, rotation = sample({"attack"}, 0, phase)
            references[phase] = rotation
        end
        for _, hz in ipairs({60, 120, 240, 480}) do
            local n = math.ceil(tracks.attack.Length * hz)
            if n > 1200 then break end
            intervals, curve = n, {}
            for i = 0, n do
                local _, _, rotation = sample({"attack"}, 0, math.min(i / n, 0.999999))
                curve[i + 1] = rotation
            end
            local errors = {}
            for _, phase in ipairs(phases) do bump(errors, "curve", references[phase], interpolate(phase)) end
            report.curveHz, report.curveSamples, report.curveDegrees = hz, #curve, errors.curveDegrees
            if report.curveDegrees <= 0.1 then break end
        end
        assert(curve, "attack bridge curve exceeds sample budget")
        report.curvePass = report.curveDegrees <= 0.1
        for _, runPhase in ipairs({0.15, 0.45, 0.75}) do
            for i = 0, 34 do
                local attackPhase = (i + 0.371) / 35
                local base = sample({"base"}, runPhase, attackPhase)
                local full, _, rotation = sample({"attack"}, runPhase, attackPhase)
                -- Reference = the existing player's full-weight upper composer:
                -- base parent chain, source bridge/children, mapped world rotation.
                for name, bone in pairs(bones) do bone.Transform = if upper[name] then full[name] else base[name] end
                correct(rotation)
                local ref, refWorld = snapshot()
                local actual = sample({"attack", "lower"}, runPhase, attackPhase)
                for name in pairs(bones) do
                    if lower[name] then bump(report, "lower", base[name], actual[name])
                    elseif name ~= profile.bridge then bump(report, "upper", full[name], actual[name]) end
                end
                correct(interpolate(attackPhase))
                local corrected, correctedWorld = snapshot()
                for name in pairs(bones) do
                    bump(report, "local", ref[name], corrected[name])
                    bump(report, "world", refWorld[name], correctedWorld[name])
                end
                report.pairs += 1
            end
        end
        local baseCurve, baseIntervals, baseHz, baseError
        local baseReferences = {}
        for _, phase in ipairs(phases) do
            local pose = sample({fadeBase}, phase, 0)
            baseReferences[phase] = pose[profile.bridge].Rotation
        end
        for _, hz in ipairs({60, 120, 240, 480}) do
            local n = math.ceil(tracks[fadeBase].Length * hz)
            if n > 1200 then break end
            baseCurve, baseIntervals, baseHz = {}, n, hz
            for i = 0, n do
                local pose = sample({fadeBase}, math.min(i/n, 0.999999), 0)
                baseCurve[i+1] = pose[profile.bridge].Rotation
            end
            local errors = {}
            for _, phase in ipairs(phases) do
                bump(errors, "curve", baseReferences[phase], BridgePose.Sample(baseCurve, n, phase))
            end
            baseError = errors.curveDegrees
            if baseError <= 0.1 then break end
        end
        assert(baseCurve, "base bridge curve exceeds sample budget")
        report.fadeSourceId, report.fadeDuration = fadeSource.assetId, tracks[fadeBase].Length
        report.baseCurveHz, report.baseCurveSamples, report.baseCurveDegrees = baseHz, #baseCurve, baseError
        report.fadePairs = 0
        report.fadeReference = "native-nlerp-bridge-lerp-v1"
        report.legacyFadeDeltaDegrees = 0
        local worst = {}
        for _, runPhase in ipairs({0.15, 0.45, 0.75}) do
            for _, attackPhase in ipairs(phases) do
                local common = sample({"base"}, runPhase, attackPhase)
                local base = sample({fadeBase}, runPhase, attackPhase)
                local full, _, rotation = sample({"attack"}, runPhase, attackPhase)
                for _, weight in ipairs({0.25, 0.5, 0.75}) do
                    -- Reference: common lower chain, native quaternion NLERP on
                    -- upper channels; keep the explicit bridge correction/Lerp.
                    -- Legacy SLERP difference is informational, not a gate.
                    for name, bone in pairs(bones) do
                        bone.Transform = if lower[name] then common[name] else relativeBlend(base[name], full[name], weight, true)
                        if upper[name] and name ~= profile.bridge then
                            bump(report, "legacyFadeDelta", base[name]:Lerp(full[name], weight), bone.Transform)
                        end
                    end
                    bridge.Transform = full[profile.bridge]
                    correct(rotation)
                    bridge.Transform = base[profile.bridge]:Lerp(bridge.Transform, weight)
                    local ref, refWorld = snapshot()
                    sample({fadeBase, "attack", "lower"}, runPhase, attackPhase, weight)
                    BridgePose.Apply(bridge, host, interpolate(attackPhase),
                        BridgePose.Sample(baseCurve, baseIntervals, runPhase), weight)
                    local actual, actualWorld = snapshot()
                    for name in pairs(bones) do
                        local region = if lower[name] then "lower" elseif name == profile.bridge then "bridge" else "upper"
                        local degrees, studs = bump(report, "fadeLocal", ref[name], actual[name])
                        worstSample(worst, region, name, degrees, studs, runPhase, attackPhase, weight)
                        degrees, studs = bump(report, "fadeWorld", refWorld[name], actualWorld[name])
                        worstSample(worst, "world", name, degrees, studs, runPhase, attackPhase, weight)
                    end
                    report.fadePairs += 1
                end
            end
        end
        for _, rates in ipairs({{0.65, 1.4}, {1.4, 0.65}}) do
            sample({"attack", "lower"}, 0.1, 0.1)
            local a, l = tracks.attack, tracks.lower
            a:AdjustSpeed(rates[1]); l:AdjustSpeed(rates[2])
            local beforeA, beforeL = a.TimePosition, l.TimePosition
            local dt = math.min(0.1, a.Length / 4, l.Length / 4)
            animator:StepAnimations(dt)
            local actualA, actualL = a.TimePosition - beforeA, l.TimePosition - beforeL
            local expectedA, expectedL = dt * rates[1], dt * rates[2]
            table.insert(report.speedTests, {attackSpeed = rates[1], lowerSpeed = rates[2], attackAdvance = actualA, lowerAdvance = actualL,
                expectedAttackAdvance = expectedA, expectedLowerAdvance = expectedL,
                pass = math.abs(actualA - expectedA) <= 0.005 and math.abs(actualL - expectedL) <= 0.005})
        end
        local pass = report.pairs == 105 and report.curvePass and report.fadePairs == 315 and baseError <= 0.1
            and report.fadeLocalDegrees <= 0.5 and report.fadeLocalStuds <= 0.005
            and report.fadeWorldDegrees <= 0.5 and report.fadeWorldStuds <= 0.005
        for _, key in ipairs({"lower", "upper", "local", "world"}) do
            pass = pass and report[key .. "Degrees"] <= 0.5 and report[key .. "Studs"] <= 0.005
        end
        for _, row in ipairs(report.speedTests) do pass = pass and row.pass end
        report.status = if pass then "LOCAL_PASS" else "BLOCKED"
        report.localChannelsPass = pass
        if not pass then
            -- Reproduce the worst sample in each region and separate native
            -- priority mixing from the bridge correction and curve interpolation.
            report.fadeDiagnostics = {}
            for _, region in ipairs({"lower", "bridge", "upper", "world"}) do
                local row = worst[region]
                local name, rp, ap, weight = row.bone, row.runPhase, row.attackPhase, row.weight
                local common = sample({"base"}, rp, ap)
                local base = sample({fadeBase}, rp, ap)
                local full, _, rotation = sample({"attack"}, rp, ap)
                for boneName, bone in pairs(bones) do
                    bone.Transform = if lower[boneName] then common[boneName] else relativeBlend(base[boneName], full[boneName], weight, true)
                end
                bridge.Transform = full[profile.bridge]
                correct(rotation)
                bridge.Transform = base[profile.bridge]:Lerp(bridge.Transform, weight)
                local ref, refWorld = snapshot()
                local isolated = sample({fadeBase, "attack"}, rp, ap, weight)
                local raw = sample({fadeBase, "attack", "lower"}, rp, ap, weight)
                local exact = {}
                BridgePose.Apply(bridge, host, rotation, base[profile.bridge].Rotation, weight)
                local exactPose, exactWorld = snapshot()
                bump(exact, "local", ref[name], exactPose[name])
                bump(exact, "world", refWorld[name], exactWorld[name])
                local probe = {region = region, bone = name, runPhase = rp, attackPhase = ap, weight = weight,
                    degrees = row.degrees, studs = row.studs, exactBridge = exact}
                if lower[name] then
                    bump(probe, "rawVsCommon", common[name], raw[name])
                elseif name ~= profile.bridge then
                    bump(probe, "rawVsIsolated", isolated[name], raw[name])
                    bump(probe, "isolatedVsLegacy", base[name]:Lerp(full[name], weight), isolated[name])
                    bump(probe, "isolatedVsNlerp", relativeBlend(base[name], full[name], weight, true), isolated[name])
                    bump(probe, "isolatedVsSlerp", relativeBlend(base[name], full[name], weight, false), isolated[name])
                else
                    bump(probe, "rawVsIsolated", isolated[name], raw[name])
                    probe.exactPositionError = (exactPose[name].Position - ref[name].Position).Magnitude
                end
                table.insert(report.fadeDiagnostics, probe)
            end
        end
        if pass and accept then
            local function encode(values, n, hz, duration)
                local samples = {}
                for i, value in ipairs(values) do
                    local _, _, _, a, b, c, d, e, f, g, h, j = value:GetComponents()
                    samples[i] = {{a, b, c, d, e, f, g, h, j}}
                end
                return {version = 1, phaseDomain = "normalized", rotation = "matrix3x3-row-major",
                    duration = duration, intervals = n, hz = hz, roots = {profile.bridge}, samples = samples}
            end
            accept(clip, report, encode(curve, intervals, report.curveHz, tracks.attack.Length),
                encode(baseCurve, baseIntervals, baseHz, tracks[fadeBase].Length))
        end
        return report
    end, debug.traceback)
    folder:Destroy()
    assert(ok, tostring(result))
    return result
end
return table.freeze(Trial)
