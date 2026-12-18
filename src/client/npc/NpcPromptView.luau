-- One reusable world-space button, anchored only to Roblox's visible NPC prompt.
local TweenService = game:GetService("TweenService")
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local View = {}
local GOLD = Color3.fromRGB(221,187,115)
local INK = Color3.fromRGB(240,226,194)

local function label(parent, name, size, color, font)
    local widget = Instance.new("TextLabel")
    widget.Name = name
    widget.Font = font
    widget.TextSize = size
    widget.TextColor3 = color
    widget.BackgroundTransparency = 1
    widget.TextXAlignment = Enum.TextXAlignment.Left
    widget.TextTruncate = Enum.TextTruncate.AtEnd
    widget.Active = false
    Text.Manual(widget)
    widget.Parent = parent
    return widget
end

function View.Create(playerGui)
    local gui = Instance.new("BillboardGui")
    gui.Name = "Game1NpcPrompt"
    gui.Active = true
    gui.Enabled = false
    gui.AlwaysOnTop = true
    gui.ResetOnSpawn = false
    gui.StudsOffsetWorldSpace = Vector3.new(0,3.3,0)
    gui.Size = UDim2.fromOffset(184,52)
    gui.Parent = playerGui

    local button = Instance.new("TextButton")
    button.Name = "Talk"
    button.Size = UDim2.fromScale(1,1)
    button.Text = ""
    button.Active = true
    button.Selectable = false -- the game's native prompt handles E/gamepad directly
    button.ClipsDescendants = true
    Theme.Apply(button)
    button.Parent = gui
    local round = Instance.new("UICorner")
    round.CornerRadius = UDim.new(0,10)
    round.Parent = button
    local edge = Instance.new("UIStroke")
    edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    edge.Color = GOLD
    edge.Transparency = .50
    edge.Parent = button

    local art = Instance.new("Frame")
    art.Name = "DialogueIcon"
    art.BackgroundTransparency = 1
    art.Active = false
    art.AnchorPoint = Vector2.new(0,.5)
    art.Position = UDim2.new(0,10,.5,0)
    art.Size = UDim2.fromOffset(28,28)
    art.Parent = button
    Icons.Mount(art,"Dialogue",GOLD,1)
    local action = label(button,"ActionText",15,GOLD,Enum.Font.GothamBold)
    action.Position = UDim2.fromOffset(46,8)
    local actor = label(button,"NpcName",12,INK,Enum.Font.GothamMedium)
    actor.Position = UDim2.fromOffset(46,28)

    local key = label(button,"InputHint",13,GOLD,Enum.Font.GothamBold)
    key.Size = UDim2.fromOffset(38,28)
    key.AnchorPoint = Vector2.new(1,.5)
    key.Position = UDim2.new(1,-8,.5,0)
    key.TextXAlignment = Enum.TextXAlignment.Center
    local keyEdge = Instance.new("UIStroke")
    keyEdge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    keyEdge.Color = GOLD
    keyEdge.Transparency = .5
    keyEdge.Parent = key
    local keyShape = Instance.new("UICorner")
    keyShape.CornerRadius = UDim.new(0,6)
    keyShape.Parent = key

    local fill = Instance.new("Frame")
    fill.Name = "HoldProgress"
    fill.AnchorPoint = Vector2.new(0,1)
    fill.Position = UDim2.fromScale(0,1)
    fill.Size = UDim2.fromOffset(0,3)
    fill.BackgroundColor3 = GOLD
    fill.BorderSizePixel = 0
    fill.Active = false
    fill.Parent = button
    local tween
    local function progress(seconds)
        if tween then tween:Cancel(); tween=nil end
        fill.Size = UDim2.fromOffset(0,3)
        if seconds and seconds>0 then
            tween=TweenService:Create(fill,TweenInfo.new(seconds,Enum.EasingStyle.Linear),{Size=UDim2.new(1,0,0,3)})
            tween:Play()
        end
    end

    return table.freeze({
        Button=button,
        Show=function(anchor, verb, name, hint)
            gui.Adornee=anchor
            gui.Enabled=anchor~=nil
            action.Text, actor.Text, key.Text=verb,name,hint
            local withKey = hint~=""
            gui.Size = UDim2.fromOffset(if withKey then 222 else 184,52)
            key.Visible=withKey
            local right = if withKey then -96 else -55
            action.Size = UDim2.new(1,right,0,20)
            actor.Size = UDim2.new(1,right,0,15)
        end,
        Hold=progress,
    })
end

return table.freeze(View)
