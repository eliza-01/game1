-- Shared local-only drag for window headers, never the whole window.
local Input = game:GetService("UserInputService")
local Gui = game:GetService("GuiService")
local HeaderDrag = {}
local current
local GRIP_WIDTH, GRIP_HEIGHT = 44, 24
local WINDOW_WIDTH, WINDOW_HEIGHT = 50, 30

-- Read the live XP strip, in the destination ScreenGui coordinate space.
-- Hidden/not yet mounted HUDs retain the existing safe opening fallback.
function HeaderDrag.ProgressionTop(screen)
    local hud=screen.Parent and screen.Parent:FindFirstChild("Game1PlayerHealth")
    local hp=hud and hud:FindFirstChild("HealthTrack")
    local xp=hp and hp:FindFirstChild("ProgressionTrack")
    if hud and hud.Enabled and xp and xp.Visible and xp.AbsoluteSize.Y>0 then
        return xp.AbsolutePosition.Y+xp.AbsoluteSize.Y-screen.AbsolutePosition.Y+2
    end
    return nil
end

local function overlap(a1, a2, b1, b2)
    return math.max(0,math.min(a2,b2)-math.max(a1,b1))
end

local function mobileAxis(extent, size, anchor, offset, scale, safeFrom, safeTo, keep)
    if extent <= 0 or size <= 0 or safeTo <= safeFrom then return offset end
    keep = math.min(keep,size,safeTo-safeFrom)
    local center = extent*scale
    local pivot = size*anchor
    return math.clamp(center+offset,safeFrom+keep-size+pivot,safeTo-keep+pivot)-center
end

local function recoveryPosition(left,top,right,bottom,safe,close)
    local w,h = math.min(GRIP_WIDTH,safe.r-safe.l),math.min(GRIP_HEIGHT,safe.b-safe.t)
    if w <= 0 or h <= 0 then return end
    local l,t,r,b = math.max(left,safe.l),math.max(top,safe.t),math.min(right,safe.r),math.min(bottom,safe.b)
    local x,y = math.clamp(l,safe.l,safe.r-w),math.clamp(t,safe.t,safe.b-h)
    -- Normally use the visible window edge. Never cover the close button:
    -- at a very small corner expose a tab immediately beside the window.
    local function free(gx,gy)
        return not close or overlap(gx,gx+w,close.l,close.r)==0 or overlap(gy,gy+h,close.t,close.b)==0
    end
    local bx,by = math.clamp(r-w,safe.l,safe.r-w),math.clamp(b-h,safe.t,safe.b-h)
    if free(x,y) then return x,y,w,h end
    if b-t>=h and free(x,by) then return x,by,w,h end
    if r-l>=w and free(bx,y) then return bx,y,w,h end
    if b+2+h<=safe.b then return x,b+2,w,h end
    if t-2-h>=safe.t then return x,t-2-h,w,h end
    if r+2+w<=safe.r then return r+2,y,w,h end
    if l-2-w>=safe.l then return l-2-w,y,w,h end
    -- A viewport smaller than both the tab and the close button prefers Close.
    return nil
end

local function clampAxis(extent, size, anchor, offset, scale, topIfOversized)
    if extent <= 0 or size <= 0 then return offset end
    local center = extent * scale
    if size > extent then
        local left = if topIfOversized then 0 else (extent - size) / 2
        return left + size * anchor - center
    end
    local margin = math.min(8, (extent - size) / 2)
    return math.clamp(center + offset, margin + size*anchor, extent - margin - size*(1-anchor)) - center
end

local function isFront(handle, playerGui, position)
    for _, object in ipairs(playerGui:GetGuiObjectsAtPosition(position.X,position.Y)) do
        if object == handle then return true end
        if object.Active or object:IsA("GuiButton") then
            local ancestor, passthrough = object, false
            while ancestor and ancestor ~= playerGui do
                if ancestor:GetAttribute("WorldInputPassthrough") == true then passthrough = true; break end
                ancestor = ancestor.Parent
            end
            if not passthrough then return false end
        end
    end
    return false
end

function HeaderDrag.Bind(handle, window, screen, defaultPosition, remembered, initialMobile, mobileOpening)
    local playerGui = screen.Parent
    local base = defaultPosition
    local pose = remembered or {}
    local alive = true
    local gesture, steps
    local mobile = initialMobile == true
    local edge, edgeConnection, begin
    handle.Active = true
    local function showEdge(x,y,w,h)
        if not x or not window.Visible or not screen.Enabled then
            if edge then edge.Visible = false end
            return
        end
        if not edge then
            edge = Instance.new("TextButton")
            edge.Name = "WindowEdgeGrip"
            edge.Text = "•••"
            edge.TextColor3 = Color3.fromRGB(221,187,115)
            edge.TextSize = 15
            edge.Font = Enum.Font.GothamBold
            edge.BackgroundColor3 = Color3.fromRGB(24,33,42)
            edge.BackgroundTransparency = .12
            edge.BorderSizePixel = 0
            edge.AutoLocalize = false
            edge.AutoButtonColor = false
            edge.Selectable = false
            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(0,5)
            corner.Parent = edge
            edgeConnection = edge.InputBegan:Connect(function(press) begin(edge,press) end)
            edge.Parent = screen
        end
        edge.Position = UDim2.fromOffset(x,y)
        edge.Size = UDim2.fromOffset(w,h)
        edge.ZIndex = handle.ZIndex + 1
        edge.Visible = true
    end
    local function layout()
        local viewport, size = screen.AbsoluteSize, window.AbsoluteSize
        local anchor = window.AnchorPoint
        local desiredX, desiredY = base.X.Offset+(pose.x or 0),base.Y.Offset+(pose.y or 0)
        local x,y,safe
        -- Keep the first opening neatly in view. Once actually dragged, only
        -- the recoverable mobile bounds constrain movement and future resize.
        if mobile and (pose.x~=nil or pose.y~=nil) and size.X>0 and size.Y>0 then
            -- GetInsetArea and GuiBase2d.AbsolutePosition share CoreUI coordinates.
            -- Leave content under insets renderable, while the actual grip stays safe.
            local area = Gui:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
            local origin = screen.AbsolutePosition
            safe = {l=area.Min.X-origin.X,t=area.Min.Y-origin.Y,r=area.Max.X-origin.X,b=area.Max.Y-origin.Y}
            x=mobileAxis(viewport.X,size.X,anchor.X,desiredX,base.X.Scale,safe.l,safe.r,WINDOW_WIDTH)
            y=mobileAxis(viewport.Y,size.Y,anchor.Y,desiredY,base.Y.Scale,safe.t,safe.b,WINDOW_HEIGHT)
        else
            x=clampAxis(viewport.X,size.X,anchor.X,desiredX,base.X.Scale,false)
            y=clampAxis(viewport.Y,size.Y,anchor.Y,desiredY,base.Y.Scale,true)
            if mobile and mobileOpening and viewport.X>0 and viewport.Y>0 and size.X>0 and size.Y>0 then
                local top=viewport.Y*base.Y.Scale+y-size.Y*anchor.Y
                local left=viewport.X*base.X.Scale+x-size.X*anchor.X
                -- The HUD origin may precede the Core area on a real device.
                -- Always resolve the actual top floor in this ScreenGui's space.
                local xpTop=if mobileOpening.alignProgression then HeaderDrag.ProgressionTop(screen) else nil
                if xpTop then
                    local scale=size.Y/math.max(1,window.Size.Y.Offset)
                    local inset=(mobileOpening.bodyTopInset or 0)*scale
                    y=xpTop-inset+size.Y*anchor.Y-viewport.Y*base.Y.Scale
                elseif mobileOpening.topFloor then
                    local floor=mobileOpening.topFloor(left,size)
                    y-=math.clamp(top-floor,0,mobileOpening.liftPx)
                end
            end
        end
        local old = window.Position
        if old.X.Scale ~= base.X.Scale or old.Y.Scale ~= base.Y.Scale or old.X.Offset ~= x or old.Y.Offset ~= y then
            window.Position = UDim2.new(base.X.Scale,x,base.Y.Scale,y)
        end
        if safe then
            local left,top = viewport.X*base.X.Scale+x-size.X*anchor.X,viewport.Y*base.Y.Scale+y-size.Y*anchor.Y
            -- Both window headers start at the top-left; AbsoluteSize already includes UIScale.
            local hsize = handle.AbsoluteSize
            local minWidth,minHeight=math.min(GRIP_WIDTH,safe.r-safe.l),math.min(GRIP_HEIGHT,safe.b-safe.t)
            if minWidth>0 and minHeight>0 and (overlap(left,left+hsize.X,safe.l,safe.r)<minWidth
                or overlap(top,top+hsize.Y,safe.t,safe.b)<minHeight) then
                local close = window:FindFirstChild("Close")
                local blocked
                if close and close.Visible then
                    local cp,wp,cs = close.AbsolutePosition,window.AbsolutePosition,close.AbsoluteSize
                    local l,t = left+cp.X-wp.X,top+cp.Y-wp.Y
                    blocked = {l=l,t=t,r=l+cs.X,b=t+cs.Y}
                end
                showEdge(recoveryPosition(left,top,left+size.X,top+size.Y,safe,blocked))
            else
                showEdge(nil)
            end
        else
            showEdge(nil)
        end
        return x, y
    end
    local function cancel()
        if steps then
            for _, c in ipairs(steps) do c:Disconnect() end
            steps = nil
        end
        if current == gesture then current = nil end
        gesture = nil
    end
    local function refit()
        cancel()
        layout()
    end
    local links = {screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit),
        window:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit),
        handle:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit),
        screen:GetPropertyChangedSignal("AbsolutePosition"):Connect(function() if mobile then refit() end end),
        Gui:GetPropertyChangedSignal("TopbarInset"):Connect(function() if mobile then refit() end end)}
    table.insert(links,window:GetPropertyChangedSignal("Visible"):Connect(function()
        if not window.Visible then cancel();showEdge(nil) else
            if mobile and mobileOpening and mobileOpening.alignProgression and HeaderDrag.ProgressionTop(screen) then
                pose.x,pose.y=nil,nil
            end
            layout()
        end
    end))
    table.insert(links,screen:GetPropertyChangedSignal("Enabled"):Connect(function()
        if not screen.Enabled then cancel();showEdge(nil) else layout() end
    end))
    begin = function(target,press)
        local kind = press.UserInputType
        if not alive or current or not window.Visible or not screen.Enabled
            or (kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1)
            or not target.Visible or not isFront(target,playerGui,press.Position) then return end
        local x,y = layout()
        local state = {start=press.Position, x=x, y=y, moved=false}
        gesture,current=state,state
        steps = {
            Input.InputChanged:Connect(function(point)
                if gesture ~= state then return end
                if point.UserInputState == Enum.UserInputState.Cancel and point == press then cancel(); return end
                if (kind == Enum.UserInputType.Touch and point ~= press)
                    or (kind == Enum.UserInputType.MouseButton1 and point.UserInputType ~= Enum.UserInputType.MouseMovement) then return end
                local origin = state.last or state.start
                local dx, dy = point.Position.X-origin.X, point.Position.Y-origin.Y
                local threshold = if kind == Enum.UserInputType.Touch then 8 else 4
                if not state.moved and dx*dx+dy*dy < threshold*threshold then return end
                state.moved = true
                pose.x,pose.y=state.x+dx-base.X.Offset,state.y+dy-base.Y.Offset
                state.x,state.y=layout()
                state.last=point.Position
                -- Do not accumulate invisible overshoot beyond an edge.
                pose.x,pose.y=state.x-base.X.Offset,state.y-base.Y.Offset
            end),
            Input.InputEnded:Connect(function(point)
                if gesture == state and point.UserInputType == kind and (kind ~= Enum.UserInputType.Touch or point == press) then cancel() end
            end),
            Input.WindowFocusReleased:Connect(cancel),
        }
    end
    table.insert(links,handle.InputBegan:Connect(function(press) begin(handle,press) end))
    handle.Destroying:Once(function()
        alive = false
        cancel()
        for _, connection in ipairs(links) do connection:Disconnect() end
        if edgeConnection then edgeConnection:Disconnect() end
        if edge then edge:Destroy() end
    end)
    layout()
    return function(newDefault,touchLayout)
        if not alive then return end
        local changed = newDefault.X.Scale ~= base.X.Scale or newDefault.Y.Scale ~= base.Y.Scale
            or newDefault.X.Offset ~= base.X.Offset or newDefault.Y.Offset ~= base.Y.Offset
        local nextMobile = touchLayout == true
        if changed or mobile ~= nextMobile then
            base,mobile = newDefault,nextMobile
            refit()
        else layout() end
    end
end

return table.freeze(HeaderDrag)
