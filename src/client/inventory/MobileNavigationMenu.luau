-- Mobile-only modal navigation. Reuses the four existing launcher owners.
local GuiService=game:GetService("GuiService")
local Controls=require(script.Parent.Parent:WaitForChild("HudControlView"))
local Layout=require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))
local Menu={}
local LAYER=80
local GAP=10
local ROW_TOP_GAP=8

function Menu.Create(gui,panel,raiseLayer)
    local overlay=Instance.new("TextButton")
    overlay.Name="MobileNavigationOverlay"
    overlay.Text=""
    overlay.BackgroundColor3=Color3.fromRGB(0,0,0)
    overlay.BackgroundTransparency=.35
    overlay.BorderSizePixel=0
    overlay.AutoButtonColor=false
    overlay.Active=true
    overlay.Visible=false
    overlay.ZIndex=LAYER
    overlay.Parent=gui
    local burger=Instance.new("TextButton")
    burger.Name="MobileMenuToggle"
    burger.Text=""
    burger.BackgroundColor3=Color3.fromRGB(25,27,31)
    burger.BackgroundTransparency=.18
    burger.BorderSizePixel=0
    burger.AutoButtonColor=false
    burger.AnchorPoint=Vector2.new(1,0)
    burger.ZIndex=LAYER+8
    burger.Visible=false
    burger.Parent=gui
    local corner=Instance.new("UICorner")
    corner.CornerRadius=UDim.new(.5,0)
    corner.Parent=burger
    local bars={}
    for i=1,3 do
        local line=Instance.new("Frame")
        line.Name="Bar"..i
        line.AnchorPoint=Vector2.zero
        bars[i]=line
        line.BackgroundColor3=Color3.fromRGB(239,217,164)
        line.BorderSizePixel=0
        line.Active=false
        line.Interactable=false
        line.ZIndex=burger.ZIndex+1
        line.Parent=burger
        local round=Instance.new("UICorner")
        round.CornerRadius=UDim.new(.5,0)
        round.Parent=line
    end
    local buttons={panel.QuestButtons[1],panel.LibraryToggles.social,panel.LibraryToggles.skills,panel.Toggle}
    local playerGui=gui.Parent
    local debug=Instance.new("TextButton")
    debug.Name="MobileDebugToggle"
    debug.Text="DBG +"
    debug.Font=Enum.Font.GothamBold
    debug.TextColor3=Color3.fromRGB(239,217,164)
    debug.TextSize=12
    debug.BackgroundColor3=Color3.fromRGB(28,37,48)
    debug.BorderSizePixel=0
    debug.AnchorPoint=Vector2.new(1,0)
    debug.ZIndex=LAYER+4
    debug.Visible=false
    debug.Parent=gui
    local debugCorner=Instance.new("UICorner")
    debugCorner.CornerRadius=UDim.new(0,8)
    debugCorner.Parent=debug
    local function debugRequest()
        local dock=playerGui:FindFirstChild("Game1DebugDockGui")
        return dock and dock:FindFirstChild("ToggleRequested")
    end
    local function paintDebug()
        debug.Text=if playerGui:GetAttribute("Game1DebugDockExpanded")==true then "DBG −" else "DBG +"
    end
    local debugLink=playerGui:GetAttributeChangedSignal("Game1DebugDockExpanded"):Connect(paintDebug)
    gui.Destroying:Once(function() debugLink:Disconnect() end)
    local touch,opened,raised=false,false,false
    local function publishAvailability()
        playerGui:SetAttribute("Game1MobileNavigationAvailable",touch and gui.Enabled or nil)
    end
    local availabilityLink=gui:GetPropertyChangedSignal("Enabled"):Connect(publishAvailability)
    gui.Destroying:Once(function()
        availabilityLink:Disconnect()
        playerGui:SetAttribute("Game1MobileNavigationAvailable",nil)
    end)
    local function present()
        burger.Visible=touch
        publishAvailability()
        overlay.Visible=touch and opened
        overlay.Modal=overlay.Visible
        debug.Visible=overlay.Visible and debugRequest()~=nil
        paintDebug()
        if touch then
            for _,button in ipairs(buttons) do button.Visible=opened end
        end
        local elevate=touch and opened
        if elevate~=raised then
            for _,button in ipairs(buttons) do raiseLayer(button,if elevate then LAYER else -LAYER) end
            raised=elevate
        end
    end
    local function resize(width,height,mobile)
            touch=mobile==true
            if not touch then opened=false;present();return end
            local device=GuiService:GetInsetArea(Enum.ScreenInsets.DeviceSafeInsets)
            local core=GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
            local screen=GuiService:GetInsetArea(Enum.ScreenInsets.None)
            local top=Layout.MobileTopRight(width,height,Controls.FramePx("Coins",true),Controls.FramePx("InventoryToggle",true))
            local right=device.Max.X-core.Max.X-Layout.TopRightMargin
            local y=device.Min.Y-core.Min.Y+Layout.TopRightTop
            burger.Position=UDim2.new(1,right,0,y)
            burger.Size=UDim2.fromOffset(top.menu,top.menu)
            local barWidth=math.max(1,math.floor(top.menu*.52+.5))
            local barHeight=math.max(1,math.floor(top.menu*.075+.5))
            local pitch=math.max(barHeight+1,math.floor(top.menu*.20+.5))
            local left=math.floor((top.menu-barWidth)/2)
            local first=math.floor((top.menu-(2*pitch+barHeight))/2)
            for i,line in ipairs(bars) do
                line.Size=UDim2.fromOffset(barWidth,barHeight)
                line.Position=UDim2.fromOffset(left,first+(i-1)*pitch)
            end
            overlay.Position=UDim2.fromOffset(screen.Min.X-core.Min.X,screen.Min.Y-core.Min.Y)
            overlay.Size=UDim2.fromOffset(screen.Max.X-screen.Min.X,screen.Max.Y-screen.Min.Y)
            local count=#buttons+(if debugRequest() then 1 else 0)
            local cap=math.max(1,math.floor((width-2*Layout.TopRightMargin-GAP*(count-1))/count))
            local offset=right
            -- The row is right-aligned, in reading order, under the burger.
            for i=#buttons,1,-1 do
                local button=buttons[i]
                local wanted=Controls.FramePx(button.Name,true)
                local size=math.max(1,math.min(cap,if wanted>0 then wanted else 44,84))
                button.AnchorPoint=Vector2.new(1,0)
                button.Size=UDim2.fromOffset(size,size)
                button.Position=UDim2.new(1,offset,0,y+top.menu+ROW_TOP_GAP)
                offset-=size+GAP
            end
            debug.Size=UDim2.fromOffset(math.min(44,cap),math.min(44,cap))
            debug.Position=UDim2.new(1,offset,0,y+top.menu+ROW_TOP_GAP)
            present()
    end
    local function refreshDebug(child)
        if child.Name=="Game1DebugDockGui" and touch then resize(gui.AbsoluteSize.X,gui.AbsoluteSize.Y,touch) end
    end
    local added=playerGui.ChildAdded:Connect(refreshDebug)
    local removed=playerGui.ChildRemoved:Connect(refreshDebug)
    gui.Destroying:Once(function() added:Disconnect();removed:Disconnect() end)
    return {
        Toggle=burger,Overlay=overlay,DebugToggle=debug,
        TriggerDebug=function()
            local request=debugRequest()
            if request and request:IsA("BindableEvent") then request:Fire() end
        end,
        SetOpen=function(value) opened=value==true and touch;present() end,
        Resize=resize,
    }
end
return table.freeze(Menu)
