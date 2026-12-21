-- One reusable world-space button, anchored only to Roblox's visible NPC prompt.
local TweenService = game:GetService("TweenService")
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Controls = require(script.Parent.Parent:WaitForChild("HudControlView"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local View = {}
local GOLD = Color3.fromRGB(221,187,115)
local INK = Color3.fromRGB(240,226,194)
local CONTROL = "NpcTalk"
local AUTO_HEIGHT, AUTO_ICON = 52, 28

local function px(value)
    return math.floor(value+.5)
end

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
    gui.Size = UDim2.fromOffset(184,AUTO_HEIGHT)
    gui.Parent = playerGui

    local button = Instance.new("TextButton")
    button.Name = "Talk"
    button.Size = UDim2.fromScale(1,1)
    button.Text = ""
    button.Active = true
    button.Selectable = false -- the game's native prompt handles E/gamepad directly
    button.ClipsDescendants = true
    Theme.Apply(button)
    local nativeFill = button.BackgroundTransparency
    button.Parent = gui
    local round = Instance.new("UICorner")
    round.CornerRadius = UDim.new(0,10)
    round.Parent = button
    local edge = Instance.new("UIStroke")
    edge.Name = "TalkFrame"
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
    art.Size = UDim2.fromOffset(AUTO_ICON,AUTO_ICON)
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

    local lastTouch, lastHint
    local function layout(touch, withKey)
        if lastTouch==touch and lastHint==withKey then return end
        lastTouch,lastHint=touch,withKey
        local requested=Controls.FramePx(CONTROL,touch)
        local pct, framed, _, backgroundOnly=Controls.IconPresentation(CONTROL,touch)
        local height=if requested>0 then math.clamp(requested,44,96) else AUTO_HEIGHT
        local scale=height/AUTO_HEIGHT
        -- Billboard pixel offsets scale the actual button rectangle. On phones
        -- cap its width independently so large settings don't swallow the screen.
        local width=px((if withKey then 222 else 184)*scale)
        if touch then width=math.min(width,if withKey then 270 else 248) end
        gui.Size=UDim2.fromOffset(width,height)
        button.BackgroundTransparency=if framed~=false or backgroundOnly then nativeFill else 1
        edge.Enabled=framed~=false and not backgroundOnly
        round.CornerRadius=UDim.new(0,px(10*scale))

        local left=px(10*scale)
        local hintWidth=px(38*scale)
        local hintPadding=px(8*scale)
        local right=if withKey then hintWidth+2*hintPadding-4 else px(9*scale)
        -- The requested image cannot cover the keycap or truncate both labels
        -- to nothing, even when the profile requests a very large glyph.
        local iconSize=px(if pct>0 then height*pct/100 else AUTO_ICON*scale)
        iconSize=math.max(1,math.min(iconSize,height-4,width-left-right-px(8*scale)-56))
        art.Position=UDim2.new(0,left,.5,0)
        art.Size=UDim2.fromOffset(iconSize,iconSize)
        local textX=left+iconSize+px(8*scale)
        local textWidth=width-textX-right
        local textScale=math.min(scale,if touch then 1.25 else scale)
        action.TextSize=px(15*textScale)
        actor.TextSize=px(12*textScale)
        action.Position=UDim2.fromOffset(textX,px(8*scale))
        actor.Position=UDim2.fromOffset(textX,px(28*scale))
        action.Size=UDim2.fromOffset(textWidth,px(20*scale))
        actor.Size=UDim2.fromOffset(textWidth,px(15*scale))
        key.Size=UDim2.fromOffset(hintWidth,px(28*scale))
        key.Position=UDim2.new(1,-hintPadding,.5,0)
        key.TextSize=px(13*textScale)
        key.Visible=withKey
    end

    return table.freeze({
        Button=button,
        Show=function(anchor, verb, name, hint, touch)
            gui.Adornee=anchor
            gui.Enabled=anchor~=nil
            if not anchor then return end
            action.Text, actor.Text, key.Text=verb,name,hint
            layout(touch,hint~="")
        end,
        Hold=progress,
    })
end

return table.freeze(View)
