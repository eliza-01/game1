-- Desktop world commands: action hitboxes in one row, passive shortcut badges outside it.
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Dock = require(script.Parent:WaitForChild("WorldButtonDockLayout"))
local View = {}
local GOLD = Color3.fromRGB(221,187,115)
local TEXT = Color3.fromRGB(244,246,249)
local GAP = 7
local MIN_TARGET = 32
local ANCHOR = Vector2.new(.5,.5)

local function round(object, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,radius)
    corner.Parent = object
end

local function button(parent, row, font)
    local control = Instance.new("TextButton")
    control.Name = row.name or ("InteractionAction_" .. row.key)
    control.Active = true
    control.TextColor3 = TEXT
    control.Font = Enum.Font.GothamSemibold
    control.TextSize = font
    control.TextWrapped = true
    control.RichText = true
    control.Text = row.text
    control:SetAttribute("Game1InteractionTitle", row.title)
    Theme.Apply(control)
    round(control,8)
    if row.paint then row.paint(control) end
    control.Parent = parent
    control.Activated:Connect(row.activate)
    return control
end

local function keyBadge(gui, key, font)
    local badge = Instance.new("TextLabel")
    badge.Name = "InteractionKey_" .. key
    badge.Text = key
    badge.TextColor3 = GOLD
    badge.Font = Enum.Font.GothamBold
    badge.TextSize = font
    badge.Active = false
    badge:SetAttribute("WorldInputPassthrough",true)
    Theme.Apply(badge)
    round(badge,6)
    local rim = Instance.new("UIStroke")
    rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    rim.Color = GOLD
    rim.Thickness = 1
    rim.Transparency = .25
    rim.Parent = badge
    badge.Parent = gui
    return badge,rim
end

function View.Mount(gui, rows, info, unbound, cfg, reservedE, reservedF)
    local panel = Instance.new("Frame")
    panel.Name = "Panel"
    panel.BackgroundTransparency = 1
    panel.Active = false
    panel.Parent = gui
    local e,f
    local function mountRow(row)
        local action = button(panel,row,cfg.fontPx)
        local badge,rim = keyBadge(gui,row.key,cfg.fontPx)
        return {row=row,button=action,badge=badge,rim=rim}
    end
    for _,row in ipairs(rows) do
        if row.key=="E" then e=mountRow(row)
        elseif row.key=="F" then f=mountRow(row) end
    end
    -- A real server F retains priority. The fire status occupies this same
    -- slot only where no world action owns F.
    local localF = info~=nil and f==nil
    if localF then f=mountRow(info) end
    -- The unbound action is deliberately not a key-bearing row member.
    local extra=unbound and localF and {row=unbound,button=button(panel,unbound,cfg.fontPx)} or nil
    local tweens = nil
    local function pulse(active)
        if active and not tweens and e and f then
            local timing = TweenInfo.new(.62,Enum.EasingStyle.Sine,Enum.EasingDirection.InOut,-1,true)
            e.rim.Transparency, f.rim.Transparency = .08,.66
            tweens = {
                TweenService:Create(e.rim,timing,{Transparency=.66}),
                TweenService:Create(f.rim,timing,{Transparency=.08}),
            }
            for _,animation in ipairs(tweens) do animation:Play() end
        elseif not active and tweens then
            for _,animation in ipairs(tweens) do animation:Cancel(); animation:Destroy() end
            tweens = nil
        end
    end
    local function visible(hasActions,hasExtra)
        panel.Visible = hasActions
        if e then e.badge.Visible = hasActions end
        if f then f.badge.Visible = hasActions end
        if extra then extra.button.Visible = hasActions and hasExtra end
        if localF then info.routed(hasActions) end
        pulse(hasActions and e~=nil and f~=nil)
    end
    local function layout()
        if gui.Enabled==false then visible(false); return end
        local area = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
        local safe = area.Max-area.Min
        local buttonCount = (if e then 1 else 0)+(if f then 1 else 0)
        local badgeW = math.clamp(cfg.fontPx+14,26,44)
        local badgeH = math.clamp(cfg.fontPx+9,24,39)
        -- Keep the actual F icon in place during cooking, when E goes away.
        local left = if e then math.max(e.row.width,reservedE or 0) elseif localF then info.width else 0
        local right = if f then f.row.width else if e then (reservedF or 0) else 0
        local rowGap = if left>0 and right>0 then GAP else 0
        local leftMark = if left>0 then badgeW+GAP else 0
        local rightMark = if right>0 then badgeW+GAP else 0
        local fixed = leftMark+rightMark+rowGap
        local rawWidth = left+right
        local rawHeight = math.max(if e then e.row.height else 0,if f then f.row.height else 0)
        if rawWidth<=0 or rawHeight<=0 then visible(false); return end
        local includeExtra=extra~=nil and safe.X>=fixed+GAP+3*MIN_TARGET and safe.Y>=MIN_TARGET
        local extraWidth=if includeExtra then extra.row.width else 0
        if includeExtra then
            fixed+=GAP
            rawHeight=math.max(rawHeight,extra.row.height)
        end
        local scale = math.min(1,(safe.X-fixed)/(rawWidth+extraWidth),safe.Y/rawHeight)
        if scale<=0 or safe.Y<badgeH or math.min(rawHeight*scale,rawWidth*scale)<MIN_TARGET then
            visible(false); return
        end
        left,right=math.floor(left*scale),math.floor(right*scale)
        local w,h = fixed+left+right+math.floor(extraWidth*scale),math.max(badgeH,math.floor(rawHeight*scale))
        local base = Dock.Desktop(safe.X,safe.Y,w,h,cfg.offsetXPx,cfg.offsetYPx)
        local x = safe.X*base.X.Scale+base.X.Offset-w*ANCHOR.X
        local y = safe.Y*base.Y.Scale+base.Y.Offset-h*ANCHOR.Y
        local start = leftMark
        local panelInset = if e then (left-math.floor(e.row.width*scale))/2 else left+rowGap
        local panelRight = if f then left+rowGap+(right+math.floor(f.row.width*scale))/2
            elseif e then (left+math.floor(e.row.width*scale))/2 else 0
        local extraX=left+rowGap+right+rightMark+GAP
        if includeExtra then panelRight=extraX+math.floor(extraWidth*scale) end
        panel.Position=UDim2.fromOffset(x+start+panelInset,y)
        panel.Size=UDim2.fromOffset(math.max(0,panelRight-panelInset),h)
        local function placeAction(item,startX,lane,isLeft)
            local w2,h2=math.floor(item.row.width*scale),math.floor(item.row.height*scale)
            local inner=startX+(lane-w2)/2
            item.button.Size=UDim2.fromOffset(w2,h2)
            item.button.Position=UDim2.fromOffset(inner-panelInset,(h-h2)/2)
            item.badge.Size=UDim2.fromOffset(badgeW,badgeH)
            item.badge.Position=UDim2.fromOffset(x+start+inner+(if isLeft then -GAP-badgeW else w2+GAP),y+(h-badgeH)/2)
        end
        if e then placeAction(e,0,left,true) end
        if f then placeAction(f,left+rowGap,right,false) end
        if includeExtra then
            local extraHeight=math.floor(extra.row.height*scale)
            extra.button.Size=UDim2.fromOffset(math.floor(extraWidth*scale),extraHeight)
            extra.button.Position=UDim2.fromOffset(extraX-panelInset,(h-extraHeight)/2)
        end
        visible(buttonCount>0,includeExtra)
    end
    local resize = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local inset = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout)
    local display = gui:GetPropertyChangedSignal("Enabled"):Connect(layout)
    gui.Destroying:Once(function()
        pulse(false)
        resize:Disconnect()
        inset:Disconnect()
        display:Disconnect()
        if localF then info.routed(false) end
    end)
    layout()
end

return table.freeze(View)
