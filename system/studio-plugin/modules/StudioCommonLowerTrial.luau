-- Player common Lower authoring and native cloud parity. No gameplay controllers.
local Trial = {}
local Provider = game:GetService("AnimationClipProvider")
local RunService = game:GetService("RunService")
local Compiler = require(script.Parent.NativeLayerCompiler)

local function bump(report, key, a, b)
    local d = a:ToObjectSpace(b)
    local _, angle = d:ToAxisAngle()
    report[key .. "Degrees"] = math.max(report[key .. "Degrees"] or 0, math.deg(math.abs(angle)))
    report[key .. "Studs"] = math.max(report[key .. "Studs"] or 0, d.Position.Magnitude)
end

function Trial.Run(profile, sourceVisual, fetch, accept)
    assert(RunService:IsStudio() and not RunService:IsRunning(), "Edit required")
    assert(profile.kind == "character" and (profile.locomotionSlot == "run" or profile.locomotionSlot == "walk"), "unexpected common source")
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
        local function sample(names, runPhase, attackPhase)
            assert(not RunService:IsRunning(), "Play started")
            for _, track in pairs(tracks) do track:Stop(0) end
            animator:StepAnimations(1/240)
            for _, bone in pairs(bones) do bone.Transform = CFrame.identity end
            for _, name in ipairs(names) do
                local track = tracks[name]
                track:Play(0, 1, 0)
                track.TimePosition = track.Length * (if name == "attack" then attackPhase else runPhase)
            end
            animator:StepAnimations(1/240)
            animator:StepAnimations(1/240)
            for _, name in ipairs(names) do assert(tracks[name].IsPlaying and tracks[name].WeightCurrent > 0.99, "inactive track " .. name) end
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
            local scaled = phase * intervals
            local index = math.min(math.floor(scaled), intervals - 1)
            return curve[index + 1]:Lerp(curve[index + 2], scaled - index).Rotation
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
        local pass = report.pairs == 105 and report.curvePass
        for _, key in ipairs({"lower", "upper", "local", "world"}) do
            pass = pass and report[key .. "Degrees"] <= 0.5 and report[key .. "Studs"] <= 0.005
        end
        for _, row in ipairs(report.speedTests) do pass = pass and row.pass end
        report.status = if pass then "LOCAL_PASS" else "BLOCKED"
        report.localChannelsPass = pass
        if pass and accept then
            local samples = {}
            for i, value in ipairs(curve) do
                local _, _, _, a, b, c, d, e, f, g, h, j = value:GetComponents()
                samples[i] = {{a, b, c, d, e, f, g, h, j}}
            end
            accept(clip, report, {version = 1, phaseDomain = "normalized", rotation = "matrix3x3-row-major",
                duration = tracks.attack.Length, intervals = intervals, hz = report.curveHz, roots = {profile.bridge}, samples = samples})
        end
        return report
    end, debug.traceback)
    folder:Destroy()
    assert(ok, tostring(result))
    return result
end
return table.freeze(Trial)
