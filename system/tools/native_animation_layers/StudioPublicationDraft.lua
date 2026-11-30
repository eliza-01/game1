-- Edit-only, explicit staging. No upload, registry write or gameplay assets.
local Draft = {}
Draft.__index = Draft
Draft.Name = "__Game1NativeLayerPublicationDraft"

local function folder(parent, name)
    local value = Instance.new("Folder")
    value.Name = name
    value.Parent = parent
    return value
end
local function json(parent, name, value, encode)
    local item = Instance.new("StringValue")
    item.Name = name
    item.Value = encode(value)
    item.Parent = parent
end
local function curveChunks(parent, curve, encode)
    local container = folder(parent, "Curve")
    local data = encode(curve)
    local count = math.ceil(#data / 32768)
    container:SetAttribute("Chunks", count)
    for index = 1, count do
        local item = Instance.new("StringValue")
        item.Name = string.format("%04d", index)
        item.Value = string.sub(data, (index - 1) * 32768 + 1, index * 32768)
        item.Parent = container
    end
end
local function rotation(value)
    local _, _, _, a, b, c, d, e, f, g, h, i = value:GetComponents()
    return {a, b, c, d, e, f, g, h, i}
end
local function encodeCurve(artifact)
    local samples = {}
    for index, sample in ipairs(artifact.curve) do
        if artifact.role == "player_upper" then
            samples[index] = {rotation(sample)}
        else
            local row = {}
            for n, path in ipairs(artifact.roots) do row[n] = rotation(assert(sample[path], "missing curve root")) end
            samples[index] = row
        end
    end
    assert(#samples == artifact.intervals + 1 and #samples > 1, "invalid curve size")
    return {version = 1, phaseDomain = "normalized", rotation = "matrix3x3-row-major", duration = artifact.duration,
        intervals = artifact.intervals, hz = artifact.hz, roots = artifact.roots, samples = samples}
end
function Draft.new(encode)
    local root = folder(nil, Draft.Name)
    root:SetAttribute("Status", "AUTHORING_DRAFT_ONLY")
    root:SetAttribute("MigrationApproved", false)
    return setmetatable({root = root, layers = folder(root, "Layers"), repairs = folder(root, "SourceRepairs"),
        encode = encode, entries = {}, repairEntries = {}, layerCount = 0, repairCount = 0, caseCount = 0}, Draft)
end
local function sourceFields(profile, source)
    return {identity = profile.identity, kind = profile.kind, skeletonSignature = profile.skeletonSignature,
        sourceClipId = source.clipId, sourceAssetId = source.assetId, sourceSha256 = source.sha256, sourceRevision = source.revision}
end
local function copyClip(sequence, parent, name)
    assert(sequence:IsA("KeyframeSequence"), "not a keyframe sequence")
    local copy = assert(sequence:Clone(), "cannot stage clip")
    copy.Name = name
    copy.Parent = parent
end
function Draft:Add(profile, report, artifact)
    assert(report.localChannelsPass, "local channels failed")
    if artifact.role == "source_repair" then
        assert(report.status == "BLOCKED" and report.faceTopology and report.faceTopology.pass
            and report.bridgeCorrectionPass, "source repair diagnostic failed")
        local key = profile.candidateKey
        assert(not self.repairEntries[key], "duplicate repair")
        local meta = sourceFields(profile, profile.attack)
        meta.role = artifact.role
        meta.status = "REPAIR_REQUIRED_NOT_PUBLISHED"
        meta.diagnostic = report.faceTopology
        local entry = folder(self.repairs, profile.attack.clipId)
        copyClip(artifact.sequence, entry, "human_female_hands_attack_01")
        json(entry, "Manifest", meta, self.encode)
        self.repairEntries[key] = meta
        self.repairCount = self.repairCount + 1
        return
    end
    assert(report.status == "LOCAL_PASS", "not a validated source")
    local player = artifact.role == "player_upper"
    assert((player and profile.kind == "character" and report.bridgeCorrectionPass)
        or (artifact.role == "actor_lower" and profile.kind ~= "character" and report.actorParity and report.actorParity.pass), "layer gate failed")
    local source = player and profile.attack or profile.run
    local key = player and profile.candidateKey or (profile.identity .. "__" .. source.assetId .. "__" .. source.sha256)
    local meta = sourceFields(profile, source)
    meta.role = artifact.role
    meta.key = key
    meta.status = "POSE_VALIDATED_NOT_PUBLISHED"
    meta.mask = artifact.mask
    meta.roots = artifact.roots
    meta.curveHz = artifact.hz
    meta.intervals = artifact.intervals
    meta.duration = artifact.duration
    meta.consumers = {}
    local previous = self.entries[key]
    if previous then
        -- Same source/rig/mask can serve multiple pair validations. Never merge
        -- by asset ID alone (Guard variants have different live lower masks).
        local old = previous.meta
        for _, field in ipairs({"role", "identity", "skeletonSignature", "sourceClipId", "sourceAssetId", "sourceSha256", "sourceRevision", "curveHz", "intervals", "duration"}) do
            assert(old[field] == meta[field], "duplicate layer metadata differs: " .. field)
        end
        assert(table.concat(old.mask, "\n") == table.concat(meta.mask, "\n")
            and table.concat(old.roots, "\n") == table.concat(meta.roots, "\n"), "duplicate layer topology differs")
        -- Curves sampled from the same source must agree within the offline
        -- rotation budget before we reuse the first validated copy.
        for index, sample in ipairs(artifact.curve) do
            local first = previous.curve[index]
            local function compare(a, b)
                local _, angle = a:ToObjectSpace(b):ToAxisAngle()
                assert(math.deg(math.abs(angle)) <= 0.1, "duplicate curve differs")
            end
            if player then compare(first, sample)
            else for _, path in ipairs(meta.roots) do compare(first[path], sample[path]) end end
        end
        meta = old
    else
        local entry = folder(self.layers, profile.identity .. "__" .. artifact.role .. "__" .. source.assetId)
        copyClip(artifact.sequence, entry, source.clipId .. (player and "__upper" or "__lower"))
        curveChunks(entry, encodeCurve(artifact), self.encode)
        self.entries[key] = {meta = meta, entry = entry, curve = artifact.curve}
        self.layerCount = self.layerCount + 1
    end
    table.insert(meta.consumers, {bindingId = profile.bindingId, attack = profile.attack, locomotion = profile.run,
        slot = profile.locomotionSlot, candidateKey = profile.candidateKey})
    self.caseCount = self.caseCount + 1
end
function Draft:Finish(reports, storage)
    local passed, missing, repairs = 0, 0, 0
    local excluded = {}
    for _, row in ipairs(reports) do
        if row.status == "MISSING_LOCOMOTION" then
            missing = missing + 1
            table.insert(excluded, {identity = row.identity, bindingId = row.bindingId, slot = row.locomotionSlot, reason = row.status})
        elseif row.status == "BLOCKED" and row.faceTopology and row.faceTopology.pass and row.localChannelsPass
            and row.bridgeCorrectionPass and self.repairEntries[row.candidateKey] then repairs = repairs + 1
        else
            assert(row.status == "LOCAL_PASS" and (row.kind == "character" and row.bridgeCorrectionPass
                or row.kind ~= "character" and row.actorParity and row.actorParity.pass), "unexpected failed case: " .. row.identity)
            passed = passed + 1
        end
    end
    assert(passed > 0 and passed == self.caseCount and repairs == self.repairCount, "incomplete draft")
    assert(not storage:FindFirstChild(Draft.Name), "draft already exists; export/remove it first")
    for _, entry in pairs(self.entries) do json(entry.entry, "Manifest", entry.meta, self.encode) end
    local summary = {status = "AUTHORING_DRAFT_ONLY", layers = self.layerCount, passedPairs = passed,
        missingPairs = missing, sourceRepairs = repairs, excluded = excluded, migrationApproved = false}
    json(self.root, "Manifest", summary, self.encode)
    self.root.Parent = storage
    return summary
end
function Draft:Destroy() self.root:Destroy() end
return Draft
