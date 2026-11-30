-- Exactly one pool per client for NPC and monster locomotion composition.
local Config = require(script.Parent:WaitForChild("ActorAnimationCompositionConfig"))
local Pool = require(script.Parent:WaitForChild("SamplerPool"))
local Probe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local pool = Pool.new(Config.MaxComposedActors, Config.SamplerIdleTtlSeconds, os.clock)
-- One acquisition event, including pool reuse; never instrument each bone/frame.
function pool:Acquire(key, factory, speed, phase)
    local sampler, reason = Pool.Acquire(self, key, factory, speed, phase)
    if sampler and Probe.IsCapturing() then
        print("[M705][qa-animation] path=actor_sampler key=" .. key)
    end
    return sampler, reason
end
return pool
