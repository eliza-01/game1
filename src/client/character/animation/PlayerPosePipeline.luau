-- Shared frame order only. Attack composition, aim, movement and networking
-- retain their own ownership. No per-character RunService connections.
local RunService = game:GetService("RunService")
local PerformanceProbe = require(script.Parent.Parent.Parent:WaitForChild("PerformanceProbe"))
local AimPoseController = require(script.Parent.Parent.Parent:WaitForChild("combat"):WaitForChild("AimPoseController"))
local PoseTrace = require(script.Parent:WaitForChild("PlayerAttackPoseTrace"))
local Pipeline = {}

-- One scheduler for local and observer instances; no scan of inactive players.
local activeComposers = {}
local localComposer -- read-only owner for optional Studio trace
local started = false
-- One local player attack can own a one-shot post-pose release.
local afterPose = nil
local function holdSourceTerminalPose(dt: number)
    AimPoseController.BeforeAnimation()
    for _, callbacks in pairs(activeComposers) do callbacks.hold(dt) end
end
local function step(dt: number)
    if PoseTrace.enabled then PoseTrace.BeforeComposition(dt, AimPoseController, localComposer) end
    for _, callbacks in pairs(activeComposers) do callbacks.step(dt) end
    if PoseTrace.enabled then PoseTrace.AfterComposition(localComposer) end
    AimPoseController.AfterAnimation(dt)
    if PoseTrace.enabled then PoseTrace.AfterAim(AimPoseController) end
    local pending = afterPose
    if pending and os.clock() >= pending.at then
        afterPose = nil -- consume before invoking; never run twice
        pending.callback()
    end
end
function Pipeline.Start(traceReader)
    if started then return end
    started = true
    localComposer = traceReader
    holdSourceTerminalPose = PerformanceProbe.Wrap("Animation.UpperBodyHold", holdSourceTerminalPose)
    RunService.PreAnimation:Connect(holdSourceTerminalPose)
    step = PerformanceProbe.Wrap("Animation.UpperBody", step)
    RunService.PreSimulation:Connect(step)
end

function Pipeline.ScheduleAfterPose(owner, at: number, callback)
    afterPose = {owner = owner, at = at, callback = callback}
end

function Pipeline.CancelAfterPose(owner)
    if afterPose and afterPose.owner == owner then afterPose = nil end
end

function Pipeline.Register(owner, hold, compose)
    activeComposers[owner] = {hold = hold, step = compose}
end

function Pipeline.Unregister(owner)
    activeComposers[owner] = nil
end

return table.freeze(Pipeline)
