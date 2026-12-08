-- M762/M791: server-session bake cache. No automatic startup; called by appearance policy.
-- Opaque content is retained for this session; no claimed engine eviction yet.
local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local transform = require(Shared.monster.TintAtlasProcessor)
local Cache = {}
local VERSION = "tint-lab-v4-exact"
local MAX_BYTES = 16 * 1024 * 1024 -- RGBA8 accounting, not an engine memory measurement
local MAX_ENTRIES = 16
local MAX_PENDING = 4 -- includes the one running job
local ranges = {
    hue={-180,180}, sat={0,2}, val={0,2}, bright={-1,1}, exposure={-3,3},
    contrast={0,3}, gamma={.2,3}, red={0,2}, green={0,2}, blue={0,2},
    black={0,.95}, white={.05,1}, opacity={0,1}, poster={0,32}, threshold={-1,1},
}
local flags = {gray=true, sepia=true, invert=true}
local keys = {}
for key in pairs(ranges) do table.insert(keys,key) end
for key in pairs(flags) do table.insert(keys,key) end
table.sort(keys)
local ready, pending, queue = {}, {}, {}
local draining = false
local stats = {entries=0, rgbaBytes=0, pending=0, attempts=0, generated=0, hits=0, coalesced=0, failed=0}

-- Normalize in a fixed order, including all 18 parameters and source revision.
-- No JSON dictionary ordering or decimal rounding collisions.
local function snapshot(source, version, parameters)
    assert(type(source)=="table" and type(parameters)=="table", "Expected atlas source and recipe")
    assert(version==VERSION, "Unsupported atlas processor")
    assert(type(source.assetId)=="string" and source.assetId:match("^[1-9]%d*$"), "Invalid source asset ID")
    assert(type(source.sha256)=="string" and #source.sha256==64 and source.sha256:match("^[0-9a-f]+$"), "Invalid source hash")
    assert(type(source.revision)=="number" and source.revision>=0 and source.revision<math.huge and source.revision%1==0, "Invalid source revision")
    for key in pairs(parameters) do assert(ranges[key] or flags[key], "Unknown atlas parameter: "..tostring(key)) end
    local values = {}
    local pieces = {VERSION,source.assetId,source.sha256,string.format("%.17g",source.revision)}
    for _, key in ipairs(keys) do
        local value = parameters[key]
        if flags[key] then
            assert(type(value)=="boolean", "Invalid flag: "..key)
            table.insert(pieces,if value then "1" else "0")
        else
            local limits = ranges[key]
            assert(type(value)=="number" and value>=limits[1] and value<=limits[2], "Invalid parameter: "..key)
            table.insert(pieces,string.format("%.17g",if value==0 then 0 else value))
        end
        values[key] = value
    end
    assert(values.white>values.black and values.poster%1==0, "Invalid levels or posterize")
    return table.concat(pieces,"|"), values
end

local function build(job)
    local image
    local ok, content, bytes = pcall(function()
        image = AssetService:CreateEditableImageAsync(Content.fromUri("rbxassetid://"..job.assetId))
        assert(image, "EditableImage allocation or asset access failed")
        local size = image.Size
        local amount = size.X*size.Y*4
        assert(size.X>=1 and size.Y>=1 and size.X<=1024 and size.Y<=1024, "Atlas dimensions exceed budget")
        assert(stats.rgbaBytes+amount<=MAX_BYTES, "Session atlas RGBA8 budget exceeded")
        local original = image:ReadPixelsBuffer(Vector2.zero,size)
        local scratch = buffer.create(amount)
        transform({im=image,original=original,scratch=scratch},job.parameters,function() end)
        local result, opaque = AssetService:CreateDataModelContentAsync(Content.fromObject(image))
        assert(result==Enum.CreateContentResult.Success, "Opaque bake failed: "..tostring(result))
        assert(opaque and opaque.SourceType==Enum.ContentSourceType.Opaque, "Expected opaque content")
        return opaque, amount
    end)
    -- EditableImage belongs to this job; always release it before publishing result.
    if image then image:Destroy() end
    if not ok then error(content,0) end
    return content, bytes
end

local function drain()
    while #queue>0 do
        local job = table.remove(queue,1)
        stats.attempts += 1
        local ok, content, bytes = pcall(build,job)
        if ok then
            ready[job.key] = content
            stats.entries += 1
            stats.rgbaBytes += bytes
            stats.generated += 1
            job.content = content
        else
            stats.failed += 1
            job.error = tostring(content)
            warn("[M762][atlas-cache] "..job.assetId..": "..job.error)
        end
        pending[job.key] = nil
        stats.pending -= 1
        job.done = true
        job.signal:Fire()
    end
    draining = false
end

-- Trusted server-side callers only. No RemoteEvent, no unbounded retry.
-- Returns immutable session content and HIT / COALESCED / GENERATED, or nil,error.
function Cache.Prepare(source, version, parameters)
    assert(RunService:IsServer() and RunService:IsRunning(), "Atlas preparation requires a running server")
    local key, values = snapshot(source,version,parameters)
    if ready[key] then
        stats.hits += 1
        return ready[key], "HIT", key
    end
    local job = pending[key]
    local state = "COALESCED"
    if job then
        stats.coalesced += 1
    else
        if stats.pending>=MAX_PENDING or stats.entries+stats.pending>=MAX_ENTRIES then
            return nil, "Atlas queue/session entry budget exceeded"
        end
        if stats.rgbaBytes>=MAX_BYTES then return nil, "Atlas RGBA8 budget exceeded" end
        state = "GENERATED"
        job = {key=key,assetId=source.assetId,parameters=values,signal=Instance.new("BindableEvent"),waiters=0,done=false}
        pending[key] = job
        stats.pending += 1
        table.insert(queue,job)
    end
    job.waiters += 1
    if not draining then
        draining = true
        task.defer(drain)
    end
    if not job.done then job.signal.Event:Wait() end
    job.waiters -= 1
    if job.waiters==0 then job.signal:Destroy() end
    if not job.content then return nil, job.error end
    return job.content, state, key
end

function Cache.Stats()
    return table.clone(stats)
end
return table.freeze(Cache)
