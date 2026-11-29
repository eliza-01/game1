-- Presentation only: shrink the icon, not its hit area or input owner.
local TweenService = game:GetService("TweenService")
local Input = game:GetService("UserInputService")
local Feedback = {}

function Feedback.Bind(button: GuiButton, canvas: GuiObject)
    local scale = Instance.new("UIScale")
    scale.Name = "PressScale"
    scale.Scale = 1
    scale.Parent = canvas
    local held, stateConnection, focusConnection, tween
    local function animate(value, duration)
        if tween then tween:Cancel() end
        tween = TweenService:Create(scale, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Scale = value})
        tween:Play()
    end
    local function clearHeld()
        held = nil
        if stateConnection then stateConnection:Disconnect(); stateConnection = nil end
        if focusConnection then focusConnection:Disconnect(); focusConnection = nil end
    end
    local function release()
        if not held then return end
        clearHeld()
        animate(1, 0.12)
    end
    local began = button.InputBegan:Connect(function(input)
        if held or not button.Active then return end
        if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        held = input
        animate(0.90, 0.07)
        local function changed()
            if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then release() end
        end
        stateConnection = input:GetPropertyChangedSignal("UserInputState"):Connect(changed)
        focusConnection = Input.WindowFocusReleased:Connect(release)
        changed()
    end)
    canvas.Destroying:Once(function()
        began:Disconnect()
        clearHeld()
        if tween then tween:Cancel(); tween = nil end
    end)
end

return table.freeze(Feedback)
