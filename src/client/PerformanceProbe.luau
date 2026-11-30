-- Client-only synchronous scopes. Never wrap a yielding operation (PreloadAsync,
-- InvokeServer, task.wait, etc.). Existing event scheduling remains authoritative.
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Options = require(Shared:WaitForChild("GameOptions"))
local enabled = RunService:IsStudio() or Options.ShowPublishedDebugControls()
local Probe = {}
local capture = nil
local MAX_SCOPES = 64
local bounds = {16.7, 25, 33.3, 50, 100, 125, 200}

-- A fixed number of aggregates; no event list or retained Instances. Scopes
-- may nest: their elapsed times are inclusive, never sum as total frame CPU.
function Probe.Start()
    if not enabled or capture then return false end
    capture = {started=os.clock(), frames=0, frameSum=0, maxFrame=0,
        bins={0,0,0,0,0,0,0,0}, scopes={}, scopeCount=0}
    return true
end

function Probe.IsCapturing()
    return capture ~= nil
end

function Probe.Frame(dt)
    local c = capture
    if not c then return end
    -- First interval can include the one-time start inventory before capture.
    if not c.seenFrame then c.seenFrame = true; return end
    local ms = dt * 1000
    c.frames = c.frames + 1
    c.frameSum = c.frameSum + ms
    c.maxFrame = math.max(c.maxFrame, ms)
    local index = 1
    while bounds[index] and ms > bounds[index] do index = index + 1 end
    c.bins[index] = c.bins[index] + 1
end

local function sample(c, name, ms)
    if not c or c ~= capture then return end
    local row = c.scopes[name]
    if not row then
        if c.scopeCount >= MAX_SCOPES then return end
        row = {calls=0, totalMs=0, maxMs=0, over4Ms=0, over16Ms=0}
        c.scopes[name] = row
        c.scopeCount = c.scopeCount + 1
    end
    row.calls = row.calls + 1
    row.totalMs = row.totalMs + ms
    row.maxMs = math.max(row.maxMs, ms)
    if ms > 4 then row.over4Ms = row.over4Ms + 1 end
    if ms > 16 then row.over16Ms = row.over16Ms + 1 end
end

local function finishScope(c, start, name, ok, ...)
    debug.profileend()
    if c then sample(c, name, (os.clock() - start) * 1000) end
    if not ok then error((...), 0) end
    return ...
end

function Probe.Wrap(name, callback)
    if not enabled then return callback end
    local label = "Game1/" .. name
    return function(...)
        local c = capture
        local start = c and os.clock()
        debug.profilebegin(label)
        -- Varargs preserve nil/multiple returns without a per-call result table.
        return finishScope(c, start, name, pcall(callback, ...))
    end
end

function Probe.Finish()
    local c = capture
    if not c then return nil end
    capture = nil
    return {schema=1, seconds=os.clock()-c.started, scopes=c.scopes,
        heartbeat={count=c.frames, meanMs=c.frames > 0 and c.frameSum/c.frames or 0,
            maxMs=c.maxFrame, upperBoundsMs=table.clone(bounds), bins=c.bins}}
end

return table.freeze(Probe)
