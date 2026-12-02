-- One server heartbeat for periodic combat decisions. Frame-rate attack
-- pursuit, damage events, timers and all navigation policies remain owned by
-- their existing services. The queue permits yielding Legacy path requests.
local RunService = game:GetService("RunService")
local PlayerSpatialIndex = require(script.Parent:WaitForChild("PlayerSpatialIndex"))
local Demand = require(script.Parent:WaitForChild("MnpcDemandLifecycle"))
local NavigationBudget = require(script.Parent:WaitForChild("NavigationScheduler"))
local Activity = require(script.Parent:WaitForChild("ActorActivityPolicy"))
local SpatialWake = require(script.Parent:WaitForChild("ActorSpatialWake"))
local Queue = require(script.Parent:WaitForChild("ActorAIScheduleQueue"))
local queue = Queue.new(os.clock, task.spawn, function(err)
    warn("[game1][actor-ai] decision failed: " .. tostring(err))
end)
local ActorAIScheduler = {}
local connection
local sleeping = SpatialWake.new(PlayerSpatialIndex, function(agent) queue:Wake(agent) end, Demand.PlayerWakeReach)
local function decisionCadence(cadence, agent, now, base)
    local delay, aggro = cadence(agent, now, base)
    if delay <= base and aggro == nil then return delay end
    local demandRadius, busy, demandAllows, demandEnvelope = Demand.WakeRadius(agent)
    if busy then return base end
    if aggro == nil and demandRadius == nil then return delay end
    return sleeping:Defer(agent, aggro, demandRadius, demandAllows, demandEnvelope, delay, Activity.DormantSeconds, base)
end

function ActorAIScheduler.Register(agent, interval, delay, step, onStop, phaseLocked, cadence)
    local registered = queue:Register(agent, interval, delay, function(current, now)
        sleeping:Remove(current)
        Demand.Step(current, now, Activity.Enabled)
        return step(current, now)
    end, onStop, phaseLocked, cadence and function(current, now, base)
        return decisionCadence(cadence, current, now, base)
    end)
    if not connection then
        connection = RunService.Heartbeat:Connect(function()
            PlayerSpatialIndex.BeginBatch()
            local now = os.clock()
            local ok, err = pcall(sleeping.Observe, sleeping, now)
            if ok then ok, err = pcall(queue.Pump, queue, now) end
            if ok then ok, err = pcall(Demand.Pump) end
            PlayerSpatialIndex.EndBatch()
            if not ok then error(err, 0) end
            NavigationBudget.Pump()
        end)
    end
    return registered
end

function ActorAIScheduler.Wake(agent)
    sleeping:Remove(agent)
    queue:Wake(agent)
end

function ActorAIScheduler.Remove(agent)
    sleeping:Remove(agent)
    Demand.Remove(agent.model)
    queue:Remove(agent)
end

return table.freeze(ActorAIScheduler)
