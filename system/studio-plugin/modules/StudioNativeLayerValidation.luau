-- One explicit Edit-mode action. Plugin-only clip retrieval must never run in gameplay.
local Validation = {}
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local AssetService = game:GetService("AssetService")
local provider = game:GetService("AnimationClipProvider")
local Preview = require(script.Parent.StudioTimelinePreview)
local Stand = require(script.Parent.StudioCharacterStandBuilder)
local Capture = require(script.Parent.StudioMnpcAssemblyCapture)
local Trial = require(script.Parent.NativeLayerTrial)
local ClipCache = require(script.Parent.NativeLayerClipCache)
local Draft = require(script.Parent.NativeLayerPublicationDraft)
local CommonLower = require(script.Parent.StudioCommonLowerTrial)
local PREFIX = "[M695][native-layer] "
local WORKER_PROTOCOL = 3

-- Async cloud APIs may yield indefinitely. Do not allow a late result to
-- escape into the test or into Workspace after a timeout.
local function bounded(label, seconds, work)
    local finished, expired, success, result = false, false, false, nil
    task.spawn(function()
        local ok, value = pcall(work)
        if expired then
            if ok and typeof(value) == "Instance" then value:Destroy() end
            return
        end
        success, result, finished = ok, value, true
    end)
    local deadline = os.clock() + seconds
    while not finished and os.clock() < deadline and not RunService:IsRunning() do task.wait(0.05) end
    if not finished then
        expired = true
        error(label .. " timed out or Play started", 2)
    end
    assert(success, tostring(result))
    return result
end

local function child(parent, name)
    return assert(parent:FindFirstChild(name), "Missing " .. name .. "; sync Rojo")
end

local function containsClip(node, clip, seen)
    if type(node) ~= "table" or seen[node] then return false end
    seen[node] = true
    if node.clipId == clip.clipId and tostring(node.assetId) == clip.assetId then return true end
    for _, value in pairs(node) do
        if containsClip(value, clip, seen) then return true end
    end
    return false
end

local function sourceVisual(profile)
    local shared = child(game:GetService("ReplicatedStorage"), "Game1Shared")
    local domainName = profile.kind
    assert(domainName == "character" or domainName == "monster" or domainName == "npc", "invalid profile domain")
    local prefix = if domainName == "character" then "Character" elseif domainName == "npc" then "Npc" else "Monster"
    local domain = child(shared, domainName)
    -- Generated registry modules contain data only. Require a disposable clone
    -- so a later Rojo revision is not hidden by ModuleScript's require cache.
    local module = child(domain, prefix .. "AnimationRegistry"):Clone()
    local loaded, registryData = pcall(require, module)
    module:Destroy()
    assert(loaded, tostring(registryData))
    local animationProfile = registryData.profiles[profile.identity]
    assert(animationProfile and animationProfile.skeletonSignature == profile.skeletonSignature,
        "Animation registry skeleton differs; sync and reinstall plugin")
    for _, clip in ipairs({profile.attack, profile.run, profile.weaponMovement}) do
        assert(containsClip(animationProfile, clip, {})
            or (domainName == "character" and containsClip(registryData.shared and registryData.shared[animationProfile.family], clip, {})),
            "Animation registry clip differs: " .. clip.clipId .. "; sync current registries")
    end
    if domainName == "character" then
        for _, row in ipairs(Stand.Profiles()) do
            if row.id == profile.identity then
                assert(row.row.skeleton.signature == profile.skeletonSignature, "Character skeleton differs")
                if profile.visual then
                    local id = if row.row.assembly and row.row.assembly.rig then row.row.assembly.rig.asset_id else row.row.model.assetId
                    assert(tostring(id) == profile.visual.rigAssetId, "Character visual differs; sync Studio registry")
                end
                return Stand.Build(AssetService, row)
            end
        end
        error("Character assembly is not ready: " .. profile.identity)
    end
    local registry = require(child(domain, prefix .. "Registry"))
    local definitions = if domainName == "npc" then registry.npcs else registry.monsters
    local definition = definitions[profile.identity]
    assert(definition and definition.status == "PUBLISHED" and definition.skeletonSignature == profile.skeletonSignature,
        "Actor registry skeleton differs")
    if profile.visual then
        assert(tostring(definition.modelAssetId) == profile.visual.modelAssetId
            and definition.serverStoragePath == profile.visual.serverStoragePath, "Actor visual differs; sync Studio registry")
    end
    local template = Capture.TemplateAt(definition.serverStoragePath, tostring(definition.modelAssetId))
    local rig = assert(template:Clone(), "Cannot clone FULL template")
    local ok, reason = pcall(function()
        local visual = child(rig, "ImportedRig")
        local server = child(game:GetService("ServerScriptService"), "Game1Server")
        if domainName == "monster" then
            require(child(child(server, "monster"), "MonsterRigBuilder")).EnsureRuntimeAnimationRoot(visual)
        else
            local npc = child(server, "npc")
            local equipment = require(child(npc, "NpcEquipmentService")).Resolve(profile.identity)
            local tracks = require(child(npc, "NpcAnimationTracks"))
            for _, item in ipairs({{slot = "attack", clip = profile.attack}, {slot = profile.locomotionSlot, clip = profile.run}}) do
                assert(containsClip(tracks.PublishedRows(animationProfile, item.slot, equipment.weaponSet), item.clip, {}),
                    "NPC clip not selected by runtime equipment: " .. item.clip.clipId)
            end
            assert(require(child(npc, "NpcAnimationRigBinding")).Align(visual, profile.identity, animationProfile, equipment.weaponSet),
                "NPC runtime animation binding failed")
        end
    end)
    if not ok then rig:Destroy(); error(reason, 0) end
    return rig
end

-- Fingerprint authored sparse content, not RBXM instance GUIDs. The same
-- content can reuse its ID on this exact target rig; cloud parity is still
-- required for every new consumer/source revision.
local function semanticSequence(sequence)
    local function children(node)
        local rows = {}
        for _, item in ipairs(node:GetChildren()) do
            local row
            if item:IsA("Pose") then
                row = {"Pose", item.Name, item.Weight, {item.CFrame:GetComponents()},
                    item.EasingStyle.Name, item.EasingDirection.Name, children(item)}
            elseif item:IsA("KeyframeMarker") then
                row = {"Marker", item.Name, item.Value}
            else
                error("unexpected sparse sequence child: " .. item.ClassName)
            end
            table.insert(rows, {value = row, key = HttpService:JSONEncode(row)})
        end
        table.sort(rows, function(a, b) return a.key < b.key end)
        local result = {}
        for _, row in ipairs(rows) do table.insert(result, row.value) end
        return result
    end
    local frames = {}
    for _, frame in ipairs(sequence:GetKeyframes()) do
        local row = {frame.Time, frame.Name, children(frame)}
        table.insert(frames, {value = row, key = HttpService:JSONEncode(row)})
    end
    table.sort(frames, function(a, b) return a.key < b.key end)
    local rows = {}
    for _, frame in ipairs(frames) do table.insert(rows, frame.value) end
    return HttpService:JSONEncode({sequence.Priority.Name, sequence.Loop, rows})
end

local function oneArtifact(draft)
    assert(draft.layerCount == 1 and draft.repairCount == 0, "expected one verified layer, not a source repair")
    local entry = select(2, next(draft.entries))
    local container = child(entry.entry, "Curve")
    local chunks = {}
    for i = 1, container:GetAttribute("Chunks") do
        chunks[i] = child(container, string.format("%04d", i)).Value
    end
    return entry.meta, HttpService:JSONDecode(table.concat(chunks)),
        assert(entry.entry:FindFirstChildWhichIsA("KeyframeSequence"), "validated sequence missing")
end

local function policy()
    local client = child(game:GetService("StarterPlayer").StarterPlayerScripts, "Game1Client")
    local actor = child(client, "actor")
    return {Skeleton = require(child(actor, "ActorSkeletonMap")), LowerBody = require(child(actor, "ActorLowerBodyPose"))}
end

local function runSelected(selected, cache, callback)
    return Trial.Run(selected, function(profile)
        return bounded("build " .. profile.identity, 45, function() return sourceVisual(profile) end)
    end, function(assetId)
        return cache:Copy(assetId)
    end, function(identity, stage)
        print(PREFIX .. identity .. " · " .. stage)
    end, policy(), callback)
end

local function newCache()
    return ClipCache.new(function(assetId)
        return bounded("fetch " .. assetId, 20, function() return Preview.LoadSequence(provider, assert(tonumber(assetId))) end)
    end)
end

local function casePass(row)
    return row.status == "LOCAL_PASS" and (if row.kind == "character" then row.bridgeCorrectionPass == true
        else row.actorParity ~= nil and row.actorParity.pass == true)
end

function Validation.Install(plugin, toolbar, agentBaseUrl, agentToken)
    local running, unloaded = false, false
    local currentLease
    local versions = {}
    local function request(action, payload)
        local response = HttpService:RequestAsync({Url = agentBaseUrl .. "/api/animations/native-layers/" .. action,
            Method = if payload then "POST" else "GET",
            Headers = {["X-Control-Token"] = agentToken, ["Content-Type"] = "application/json"},
            Body = if payload then HttpService:JSONEncode(payload) else nil})
        assert(response.Success, "agent HTTP " .. tostring(response.StatusCode) .. " " .. response.Body)
        return HttpService:JSONDecode(response.Body)
    end
    local function assertEdit()
        assert(not unloaded and not RunService:IsRunning(), "Edit worker interrupted")
    end
    local function sourceVersions(selected)
        for _, profile in ipairs(selected) do
            for _, source in ipairs({profile.attack, profile.run, profile.weaponMovement}) do
                local revision = source.sha256 .. ":" .. tostring(source.revision)
                local previous = versions[source.assetId]
                -- In-place Roblox replacement can leave provider/Animator
                -- caches stale in this Studio process. Fail closed once.
                assert(not previous or previous == revision,
                    "Asset " .. source.assetId .. " was replaced in-place; reopen Studio, then Retry blocked")
                versions[source.assetId] = revision
            end
        end
    end
    local function validateGroup(selected, cache, draft)
        assertEdit()
        local reports = runSelected(selected, cache, function(profile, report, artifact)
            if artifact.role ~= "source_repair" then draft:Add(profile, report, artifact) end
        end)
        assert(#reports == #selected, "incomplete layer validation")
        for _, row in ipairs(reports) do
            if not casePass(row) then
                error(row.identity .. " / " .. row.attackClipId .. " / " .. row.locomotionSlot .. ": "
                    .. tostring(row.error or row.stage or "native parity failed"), 0)
            end
        end
        return reports
    end
    local function validateCommon(job, selected, cache, draft)
        local reports, curves, baseCurves, meta, sequence, fingerprint = {}, {}, {}, nil, nil, nil
        for _, profile in ipairs(selected) do
            assertEdit()
            print(PREFIX .. profile.identity .. " / " .. profile.attack.clipId .. " / common " .. profile.locomotionSlot)
            local report = CommonLower.Run(profile, function(row)
                return bounded("build " .. row.identity, 45, function() return sourceVisual(row) end)
            end, function(id) return cache:Copy(id) end, function(clip, row, curve, baseCurve)
                local semantic = semanticSequence(clip)
                if sequence then
                    assert(semantic == fingerprint, "common lower content differs by consumer")
                    assert(math.abs(meta.duration - row.lowerDuration) < 0.001, "common lower duration differs")
                else
                    sequence = clip:Clone()
                    sequence.Parent = draft.root
                    fingerprint = semantic
                    meta = {identity = job.identity, kind = job.kind, role = job.role, skeletonSignature = job.skeletonSignature,
                        sourceClipId = job.source.clipId, sourceAssetId = job.source.assetId, sourceSha256 = job.source.sha256,
                        sourceRevision = job.source.revision, mask = row.mask, roots = {profile.bridge}, duration = row.lowerDuration, consumers = {}}
                end
                assert(not curves[profile.bindingId], "duplicate attack binding")
                curves[profile.bindingId] = curve
                baseCurves[profile.bindingId] = baseCurve
                table.insert(meta.consumers, {bindingId = profile.bindingId, attack = profile.attack, locomotion = profile.run,
                    slot = profile.locomotionSlot, candidateKey = profile.candidateKey})
            end)
            if report.localChannelsPass then
                print(PREFIX .. "FADE_PASS " .. HttpService:JSONEncode({identity = profile.identity, slot = profile.locomotionSlot,
                    attack = profile.attack.clipId, reference = report.fadeReference, pairs = report.fadePairs,
                    localDegrees = report.fadeLocalDegrees, worldDegrees = report.fadeWorldDegrees,
                    worldStuds = report.fadeWorldStuds, legacyDeltaDegrees = report.legacyFadeDeltaDegrees}))
            else
                -- Studio truncates long warning lines; emit decisive metrics
                -- first and each probe separately. The queue retains a compact reason.
                local gate = {identity = profile.identity, slot = profile.locomotionSlot, attack = profile.attack.clipId,
                    reference = report.fadeReference, legacyDeltaDegrees = report.legacyFadeDeltaDegrees,
                    pairs = report.pairs, fadePairs = report.fadePairs, curveDegrees = report.curveDegrees,
                    baseCurveDegrees = report.baseCurveDegrees, fadeLocalDegrees = report.fadeLocalDegrees,
                    fadeLocalStuds = report.fadeLocalStuds, fadeWorldDegrees = report.fadeWorldDegrees,
                    fadeWorldStuds = report.fadeWorldStuds, worldDegrees = report.worldDegrees,
                    worldStuds = report.worldStuds, localDegrees = report.localDegrees, localStuds = report.localStuds,
                    lowerDegrees = report.lowerDegrees, lowerStuds = report.lowerStuds,
                    upperDegrees = report.upperDegrees, upperStuds = report.upperStuds,
                    speedPass = report.speedTests[1].pass and report.speedTests[2].pass}
                print(PREFIX .. "FADE_GATE " .. HttpService:JSONEncode(gate))
                for _, probe in ipairs(report.fadeDiagnostics or {}) do
                    print(PREFIX .. "FADE_PROBE " .. HttpService:JSONEncode(probe))
                end
                error(string.format("common lower parity failed: %s · fade local %.4f deg / %.6f studs · world %.4f deg / %.6f studs · curves %.4f / %.4f deg; see FADE_GATE and FADE_PROBE",
                    profile.attack.clipId, report.fadeLocalDegrees, report.fadeLocalStuds, report.fadeWorldDegrees, report.fadeWorldStuds,
                    report.curveDegrees, report.baseCurveDegrees), 0)
            end
            table.insert(reports, report)
        end
        assert(sequence and #reports == #selected, "incomplete common layer")
        return reports, meta, {version = 3, curves = curves, baseCurves = baseCurves}, sequence
    end
    local function prepareGroup(job, selected, cache, draft)
        if job.role == "player_lower" then return validateCommon(job, selected, cache, draft) end
        local reports = validateGroup(selected, cache, draft)
        local meta, curve, sequence = oneArtifact(draft)
        return reports, meta, curve, sequence
    end
    local function work(claim)
        local job = claim.job
        local token = {jobId = job.jobId, lease = claim.lease}
        currentLease = token
        running = true
        local cache = newCache()
        local draft = Draft.new(function(value) return HttpService:JSONEncode(value) end)
        local cloudDraft
        print(PREFIX .. "START " .. job.identity .. " / " .. job.name)
        local ok, result = xpcall(function()
            assertEdit()
            sourceVersions(job.profiles)
            local reports, meta, curve, sequence = prepareGroup(job, job.profiles, cache, draft)
            local clip = sequence:Clone()
            clip.Name = job.name
            local serialized, data = pcall(function()
                return game:GetService("SerializationService"):SerializeInstancesAsync({clip})
            end)
            clip:Destroy()
            assert(serialized, tostring(data))
            assert(typeof(data) == "buffer" and buffer.len(data) <= 3 * 1024 * 1024, "invalid serialized layer")
            local payload = table.clone(token)
            payload.meta, payload.curve, payload.reports = meta, curve, reports
            payload.semantic = semanticSequence(sequence)
            payload.rbxm = buffer.tostring(game:GetService("EncodingService"):Base64Encode(data))
            assertEdit()
            print(PREFIX .. "PUBLISH " .. job.name)
            local publication = request("publish", payload)
            -- Poll only the same durable operation, never blindly create again.
            for _ = 1, 2 do
                if publication.status ~= "OPERATION_PENDING" then break end
                assertEdit()
                task.wait(1)
                publication = request("publish", payload)
            end
            if publication.status == "OPERATION_PENDING" then return publication end
            assert(publication.status == "PUBLISHED_PENDING_VALIDATION" and type(publication.assetId) == "string"
                and string.match(publication.assetId, "^%d+$"), "layer asset id unavailable")
            assertEdit()
            local selected = {}
            for _, profile in ipairs(job.profiles) do
                local row = table.clone(profile)
                row.publishedLayerId = publication.assetId
                table.insert(selected, row)
            end
            cloudDraft = Draft.new(function(value) return HttpService:JSONEncode(value) end)
            local cloudReports, cloudMeta, cloudCurve = prepareGroup(job, selected, cache, cloudDraft)
            assertEdit()
            local verified = table.clone(token)
            verified.assetId, verified.meta, verified.curve, verified.reports = publication.assetId, cloudMeta, cloudCurve, cloudReports
            local response = request("verify", verified)
            return response
        end, debug.traceback)
        cache:Destroy()
        draft:Destroy()
        if cloudDraft then cloudDraft:Destroy() end
        local release = table.clone(token)
        if not ok and not unloaded and not RunService:IsRunning() then release.error = tostring(result) end
        pcall(request, "release", release)
        currentLease = nil
        running = false
        if ok then
            print(PREFIX .. "RESULT " .. HttpService:JSONEncode(result))
            return result.status == "PUBLISHED_PARITY_PASS"
        end
        warn(PREFIX .. "BLOCKED " .. job.name .. " · " .. tostring(result))
        return false
    end
    -- The existing Animations page owns enable/pause. No toolbar publication
    -- pilot, no manual export, no reinstall after changing an animation.
    task.spawn(function()
        local lastError
        while not unloaded do
            local delay = 10
            if not running and not RunService:IsRunning() then
                running = true
                local ok, claim = pcall(request, "claim", {workerProtocol = WORKER_PROTOCOL})
                running = false
                if ok then
                    lastError = nil
                    if claim.job then
                        if work(claim) then delay = 0.5 end
                    end
                elseif tostring(claim) ~= lastError then
                    lastError = tostring(claim)
                    warn(PREFIX .. "worker: " .. lastError)
                end
            end
            task.wait(delay)
        end
    end)
    plugin.Unloading:Connect(function()
        unloaded = true
        local folder = workspace:FindFirstChild("__Game1NativeLayerValidation")
        if running and folder then folder:Destroy() end
        if currentLease then pcall(request, "release", currentLease) end
    end)
end

return table.freeze(Validation)
