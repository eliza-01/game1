-- Shared authored timeline or explicitly allowed native-length midpoint fallback.
-- No guessed duration, timers, damage or track ownership.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Config = require(Shared:WaitForChild("combat"):WaitForChild("AttackTimelineConfig"))
local Timing = {}
function Timing.Resolve(row, percent, lengthProvider)
    local timing = Config.ResolveRuntime(row.clipId, percent)
    if timing or not lengthProvider then return timing end
    local length = lengthProvider(row)
    if not length or length <= 0 then return nil end
    local duration = math.max(.05, length / math.max(.01, percent / 100))
    return {duration=duration + Config.EndGuardSeconds, playbackDuration=duration, events={Hit={time=duration*.5}}}
end
return table.freeze(Timing)
