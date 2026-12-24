-- Presentation only: combat buttons, reserved skill cells, and passive floating stick.
local TweenService = game:GetService("TweenService")
local Layout = require(script.Parent:WaitForChild("MobileHudLayout"))
local InputMode = require(script.Parent.Parent.Parent:WaitForChild("UiInputMode"))
local Theme = require(script.Parent.Parent.Parent:WaitForChild("HudButtonTheme"))
local Controls = require(script.Parent.Parent.Parent:WaitForChild("HudControlView"))
local Icons = require(script.Parent.Parent.Parent:WaitForChild("HudIcons"))
local Options = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("GameOptions"))
local View = {}
local function resolve(gui)
    local size = gui.AbsoluteSize
    return Layout.Resolve(size.X,size.Y,InputMode.IsTouchLayout())
end

local PALETTE = {
    background = Color3.fromRGB(0, 0, 0),
    rim = Color3.fromRGB(240, 240, 240),
    thumb = Color3.fromRGB(255, 255, 255),
}

local function circle(parent: Instance, size: number, background: Color3, transparency: number): Frame
    local frame = Instance.new("Frame")
    frame.BackgroundColor3 = background
    frame.BackgroundTransparency = transparency
    frame.BorderSizePixel = 0
    frame.Size = UDim2.fromOffset(size, size)
    frame.Parent = parent
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = frame
    return frame
end

local function stroke(frame: GuiObject, color: Color3, transparency: number, thickness: number)
    local outline = Instance.new("UIStroke")
    outline.Color = color
    outline.Transparency = transparency
    outline.Thickness = thickness
    outline.Parent = frame
end

local function makeStick(gui: ScreenGui, name: string)
    local pad = circle(gui, 68, PALETTE.background, 0.34)
    pad.Name = name
    -- Passive discoverable home position; never captures pointer input.
    pad.Active = false
    pad.Visible = true
    pad.AnchorPoint = Vector2.new(0.5, 0.5)
    pad:SetAttribute("WorldInputPassthrough", true)
    stroke(pad, PALETTE.rim, 0.80, 1)

    local inner = circle(pad, 28, PALETTE.thumb, 0.42)
    inner.Name = "Thumb"
    inner.AnchorPoint = Vector2.new(0.5, 0.5)
    inner.Position = UDim2.fromScale(0.5, 0.5)
    inner.Visible = true
    inner.Active = false

    return { pad = pad, thumb = inner }
end

local ACTION_COLORS = {Aim = Color3.fromRGB(27, 183, 83)}
local function makeAction(gui: ScreenGui, name: string, onFrame: ((boolean) -> ())?): TextButton
    local button = Instance.new("TextButton")
    button.Name = name
    button.AnchorPoint = Vector2.new(1, 1)
    Theme.Apply(button)
    button.AutoButtonColor = true
    button.Text = ""
    button.Active = true
    button.Selectable = false
    button.ZIndex = 3
    button.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = button
    if name == "Aim" then
        Controls.Apply(button,name,{touchOnly=true,frame=true,iconScale=.61,onFrame=onFrame})
    elseif Icons.HasStandalone(name) then
        Controls.Apply(button,name,{touchOnly=true,frame=false})
    else
        Controls.Apply(button,name,{touchOnly=true})
    end
    return button
end


function View.Create(playerGui: PlayerGui)
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1MobileControls"
    gui.ResetOnSpawn = false
    gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
    gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
    gui.ClipToDeviceSafeArea = true
    gui.DisplayOrder = 15
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Enabled = false
    gui.Parent = playerGui
    local left = makeStick(gui, "MoveStick")
    local hideStick = Options.HideMoveStick()
    local showOnPress = Options.ShowMoveStickOnPress()
    left.pad.Visible = not hideStick
    local jump = makeAction(gui, "Jump")
    local attack = makeAction(gui, "Attack")
    -- Round controls have disjoint visible rims; prefer Jump in the overlapping square corner.
    jump.ZIndex=attack.ZIndex+1
    local aimFrame = true
    local aim = makeAction(gui,"Aim",function(enabled) aimFrame = enabled end)
    -- The four nearby shortcut buttons are mounted by inventory; combat owns neither their bindings nor touches.
    local result = {gui = gui, left = left, jump = jump, attack = attack, aim = aim, radius = 50}
    local automatic = false
    local target: Model? = nil
    stroke(aim, ACTION_COLORS.Aim, 0.65, 2)
    stroke(attack, ACTION_COLORS.Aim, 1, 3)
    local ring=circle(aim,32,PALETTE.background,1)
    ring.Name="AutomaticAttackRing"
    ring.AnchorPoint=Vector2.new(.5,.5)
    ring.Position=UDim2.fromScale(.5,.5)
    ring.Size=UDim2.fromScale(.94,.94)
    ring.ZIndex=aim.ZIndex+5
    ring.Active=false
    ring.Visible=false
    ring:SetAttribute("WorldInputPassthrough",true)
    stroke(ring,Color3.fromRGB(152,255,194),0,2)
    local sweep=Instance.new("UIGradient")
    sweep.Transparency=NumberSequence.new({
        NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.36,.88),
        NumberSequenceKeypoint.new(.74,.11),NumberSequenceKeypoint.new(1,0),
    })
    sweep.Parent=ring:FindFirstChildOfClass("UIStroke")
    local spin
    local function stopRing()
        if spin then
            spin:Cancel()
            spin:Destroy()
            spin=nil
        end
        ring.Visible=false
    end
    local function refreshRing()
        if not automatic or not gui.Enabled then stopRing();return end
        if spin then return end
        sweep.Rotation=0
        ring.Visible=true
        spin=TweenService:Create(sweep,TweenInfo.new(1.25,Enum.EasingStyle.Linear,Enum.EasingDirection.In,-1),
            {Rotation=360})
        spin:Play()
    end
    local ringVisibility=gui:GetPropertyChangedSignal("Enabled"):Connect(refreshRing)
    ring.Destroying:Once(function() ringVisibility:Disconnect();stopRing() end)
    local function paintAim()
        local aimOutline = aim:FindFirstChildOfClass("UIStroke")
        local attackOutline = attack:FindFirstChildOfClass("UIStroke")
        if aimOutline then
            aimOutline.Transparency = if target then 0 elseif aimFrame then 0.65 else 1
            aimOutline.Thickness = if target then 3 else 2
            aimOutline.Color = if target then Color3.fromRGB(255,255,255) else ACTION_COLORS.Aim
        end
        if attackOutline then attackOutline.Transparency = if automatic then 0 else 1 end
    end
    function result.SetAutomatic(enabled: boolean)
        automatic = enabled
        paintAim()
        refreshRing()
    end
    function result.SetAim(selected: Model?)
        target = selected
        paintAim()
    end
    function result.RestStick()
        left.pad.Visible = not hideStick
        local size = left.pad.Size.X.Offset
        local bounds = resolve(gui)
        left.pad.Position = UDim2.new(0, bounds.margin + size/2, 1, -bounds.stickBottom - size/2)
        left.pad.BackgroundTransparency = 0.78
        left.thumb.BackgroundTransparency = 0.76
        left.thumb.Position = UDim2.fromScale(0.5, 0.5)
    end
    function result.IsMoveZone(x,y,width,height)
        return Layout.IsMoveZone(x,y,width,height) or Layout.IsRestStickZone(x,y,width,height,resolve(gui))
    end
    function result.BeginStick(position: Vector2)
        left.pad.Visible = not hideStick or showOnPress
        local localPoint = position - gui.AbsolutePosition
        local half = left.pad.Size.X.Offset/2
        local size = gui.AbsoluteSize
        local x = math.clamp(localPoint.X, half, math.max(half, size.X-half))
        local lowest = size.Y-half
        if InputMode.IsTouchLayout() then
            local footer=Layout.Hotbar(size.X,size.Y)
            local startX=(size.X-footer.width)/2
            if x+half>startX-4 and x-half<startX+footer.width+4 then
                lowest-=footer.bottom+footer.size+4
            end
        end
        local y = math.clamp(localPoint.Y, half, math.max(half,lowest))
        left.pad.Position = UDim2.fromOffset(x, y)
        left.pad.BackgroundTransparency = 0.34
        left.thumb.BackgroundTransparency = 0.40
    end
    function result.Layout()
        local bounds = resolve(gui)
        result.radius = bounds.radius
        left.pad.Size = UDim2.fromOffset(bounds.stick, bounds.stick)
        left.thumb.Size = UDim2.fromOffset(math.floor(bounds.stick * 0.42), math.floor(bounds.stick * 0.42))
        for _, entry in {{jump, bounds.jump}, {attack, bounds.attack}, {aim, bounds.aim}} do
            local button, box = entry[1], entry[2]
            button.Size = UDim2.fromOffset(box.size, box.size)
            button.Position = Controls.Position(button.Name,UDim2.new(1,-box.x,1,-box.y),true)
        end
        result.RestStick()
    end
    -- MobileInputController already relayouts/reset touch on size/inset changes.
    local layoutMode = InputMode.WatchLayout(result.Layout)
    gui.Destroying:Once(function() layoutMode:Disconnect() end)
    paintAim()
    result.Layout()
    return result
end

return table.freeze(View)
