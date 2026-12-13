-- One finite, server-owned animation per felled tree. Anchored geometry moves
-- as a model; no physics simulation, replicated helper instance or idle tick.
local TweenService = game:GetService("TweenService")
local RS = game:GetService("ReplicatedStorage")
local Config = require(RS:WaitForChild("Game1Shared"):WaitForChild("combat"):WaitForChild("EntityLifecycleConfig"))
local Presentation = {}
local FALL_SECONDS = 1.2
local GROUND_HOLD_SECONDS = 2

local function halfHeight(frame, size)
    return (math.abs(frame.RightVector.Y)*size.X + math.abs(frame.UpVector.Y)*size.Y
        + math.abs(frame.LookVector.Y)*size.Z)*0.5
end

function Presentation.Begin(model, mesh, direction, onFinished)
    local start = model:GetPivot()
    local groundY = mesh.Position.Y - halfHeight(mesh.CFrame, mesh.Size)
    local hinge = Vector3.new(mesh.Position.X, groundY, mesh.Position.Z)
    local axis = Vector3.new(direction.Z, 0, -direction.X).Unit
    local function fall(alpha)
        model:PivotTo(CFrame.new(hinge)*CFrame.fromAxisAngle(axis, math.pi*0.5*alpha)
            *CFrame.new(hinge*-1)*start)
    end
    local progress = Instance.new("NumberValue")
    local currentTween, changed, completed, holdTask
    local stopped = false
    local function disconnectStage()
        if changed then changed:Disconnect(); changed = nil end
        if completed then completed:Disconnect(); completed = nil end
    end
    local function stop()
        if stopped then return end
        stopped = true
        disconnectStage()
        if holdTask then task.cancel(holdTask); holdTask = nil end
        if currentTween then currentTween:Cancel(); currentTween:Destroy(); currentTween = nil end
        progress:Destroy()
    end
    local function stage(seconds, style, easing, apply, nextStage)
        if stopped then return end
        progress.Value = 0
        local tween = TweenService:Create(progress, TweenInfo.new(seconds, style, easing), {Value=1})
        currentTween = tween
        changed = progress:GetPropertyChangedSignal("Value"):Connect(function()
            if not stopped and model.Parent then apply(progress.Value) end
        end)
        completed = tween.Completed:Connect(function(playbackState)
            if stopped or currentTween ~= tween then return end
            disconnectStage()
            currentTween = nil
            tween:Destroy()
            if playbackState ~= Enum.PlaybackState.Completed or not model.Parent then stop(); return end
            apply(1)
            nextStage()
        end)
        tween:Play()
    end
    stage(FALL_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In, fall, function()
        local fallen = model:GetPivot()
        local topY = mesh.Position.Y + halfHeight(mesh.CFrame, mesh.Size)
        local distance = math.max(2, topY-groundY+Config.CorpseSinkPaddingStuds)
        -- Hold the final fallen pose with no tween or frame work. Removal
        -- cancels this one-shot just as it cancels either motion stage.
        holdTask = task.delay(GROUND_HOLD_SECONDS, function()
            holdTask = nil
            if stopped or not model.Parent then stop(); return end
            stage(Config.DeathIdleSinkSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, function(alpha)
                model:PivotTo(fallen + Vector3.new(0, -distance*alpha, 0))
            end, function()
                stop()
                onFinished()
            end)
        end)
    end)
    return stop
end
return table.freeze(Presentation)
