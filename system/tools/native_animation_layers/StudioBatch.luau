-- Explicit authoring-only preparation. No Runtime registration or upload.
local RunService = game:GetService("RunService")
assert(RunService:IsStudio() and not RunService:IsRunning(), "M684 requires Studio Edit")
local HttpService = game:GetService("HttpService")
local provider = game:GetService("AnimationClipProvider")
local storage = game:GetService("ServerStorage")
local folderName = "__Game1NativeLayerCandidates"
assert(not storage:FindFirstChild(folderName), "candidate folder exists; review/remove it explicitly before rebuilding")
assert(plan.status == "CANDIDATES_ONLY" and not plan.publicationAllowed, "invalid candidate plan")
local staged = Instance.new("Folder")
staged.Name = folderName
staged:SetAttribute("Status", "CANDIDATES_ONLY")
staged:SetAttribute("NativeGate", "NOT_RUN")
local count = 0
local report = {}
local function compile(candidate)
    local original = provider:GetAnimationClipAsync("rbxassetid://" .. candidate.source.assetId)
    assert(original, "published clip unavailable")
    local derived
    local ok, result = pcall(function()
        assert(original:IsA("KeyframeSequence"), "unsupported clip format: " .. original.ClassName)
        local mask = plan.masks[candidate.maskId]
        assert(mask and mask.skeletonSignature == candidate.skeletonSignature and mask.maskVersion == candidate.maskVersion,
            "missing or incompatible candidate mask")
        local upper = {}
        for _, name in ipairs(mask.upper) do upper[name] = true end
        local metrics
        derived, metrics = Compiler.UpperBody(original, mask.parents, upper, Enum.AnimationPriority.Action2,
            candidate.sourceCarrier, candidate.allowSyntheticRoot)
        -- Metadata is provenance for authoring, NOT approval of actual cloud bytes.
        derived.Name = candidate.source.clipId .. "__upper__" .. string.sub(candidate.key, 1, 16)
        derived:SetAttribute("CandidateKey", candidate.key)
        derived:SetAttribute("SourceAssetId", candidate.source.assetId)
        derived:SetAttribute("SourceCarrier", candidate.sourceCarrier)
        derived:SetAttribute("SourceClipId", candidate.source.clipId)
        derived:SetAttribute("SourceCatalogSha256", candidate.source.sha256)
        derived:SetAttribute("SourceRevision", candidate.source.revision)
        derived:SetAttribute("SkeletonSignature", candidate.skeletonSignature)
        derived:SetAttribute("MaskVersion", candidate.maskVersion)
        derived:SetAttribute("MaskId", candidate.maskId)
        derived:SetAttribute("CompilerSha256", candidate.compilerSha256)
        derived:SetAttribute("Consumers", HttpService:JSONEncode(candidate.consumers))
        derived:SetAttribute("NativeGate", "NOT_RUN")
        derived.Parent = staged
        return {key = candidate.key, source = candidate.source.clipId, frames = metrics.frames,
            duration = metrics.duration, kept = metrics.kept, removed = metrics.removed, structural = metrics.structural, sourceCarrier = candidate.sourceCarrier,
            carrierKeys = metrics.carrierKeys, carrierActiveKeys = metrics.carrierActiveKeys,
            carrierNonIdentityKeys = metrics.carrierNonIdentityKeys}
    end)
    original:Destroy()
    if not ok then
        if derived then derived:Destroy() end
        error(result, 0)
    end
    return result
end
-- Sequential work keeps authoring memory bounded. All-or-nothing staging.
local ok, reason = xpcall(function()
    for _, candidate in ipairs(plan.candidates) do
        local succeeded, result = pcall(compile, candidate)
        if not succeeded then error(candidate.source.clipId .. " / " .. candidate.skeletonSignature .. ": " .. tostring(result), 0) end
        count = count + 1
        table.insert(report, result)
    end
    assert(count == #plan.candidates and count > 0, "incomplete batch")
    assert(not storage:FindFirstChild(folderName), "another candidate batch exists")
    staged.Parent = storage
end, debug.traceback)
if not ok then
    staged:Destroy()
    warn("[M684][native-layer-batch] BLOCKED " .. tostring(reason))
else
    print("[M684][native-layer-batch] " .. HttpService:JSONEncode({status = "CANDIDATES_ONLY", count = count,
        bindings = #plan.targets, clips = report, publicationAllowed = false}))
    print("[M684][native-layer-batch] candidates in ServerStorage/" .. folderName .. "; review only, do not save/publish Place with staging folder")
end
