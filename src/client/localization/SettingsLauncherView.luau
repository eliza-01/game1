-- Public CoreUI-safe placement; only the white gear is custom, not the Roblox CoreGui.
local Gui = game:GetService("GuiService")
local root = script.Parent.Parent
local Controls = require(root:WaitForChild("HudControlView"))
local Icons = require(root:WaitForChild("HudIcons"))
local Theme = require(root:WaitForChild("HudButtonTheme"))
local InputMode = require(root:WaitForChild("UiInputMode"))
local Layout = require(root:WaitForChild("HudCornerLayout"))
local Health = require(root:WaitForChild("combat"):WaitForChild("HealthUiSettings"))
local View = {}

function View.Decorate(button: TextButton)
    local corner = button:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
    corner.CornerRadius=UDim.new(.5,0)
    corner.Parent=button
    button.BorderSizePixel=0
    button.Active=true
    local clipOriginal=button.ClipsDescendants==true

    local displayedStyle, displayedTouch, nativeGlyph, refreshClassic
    local function refresh()
        local touch=InputMode.IsTouchLayout()
        local pct, backdrop, native, backgroundOnly=Controls.IconPresentation("Settings",touch)
        if native~=displayedStyle or touch~=displayedTouch then
            displayedStyle,displayedTouch=native,touch
            button.AutoButtonColor=false
            if native then
                button.BackgroundColor3=Color3.fromRGB(0,0,0)
                -- Use the existing authored Settings art unchanged on the black circle.
                local _,glyph=Icons.Apply(button,"Settings",nil,.61)
                glyph:SetAttribute("WorldInputPassthrough",true)
                nativeGlyph,refreshClassic=glyph,nil
            else
                button.BackgroundColor3=Color3.fromRGB(255,255,255)
                button.BackgroundTransparency=0
                button.AutoButtonColor=true
                if touch then Theme.Apply(button) end
                nativeGlyph=nil
                button.ClipsDescendants=clipOriginal
                refreshClassic=Controls.Apply(button,"Settings",{
                    frame=false, manualDevice=true,
                    color=if touch then Color3.fromRGB(235,239,243) else Color3.fromRGB(0,0,0),
                })
            end
        end
        if nativeGlyph then
            local filled=backgroundOnly or backdrop~=false
            local scale=if not filled then 1 elseif pct>0 then pct/100 else .61
            button.BackgroundTransparency=if filled then 0 else 1
            button.ClipsDescendants=clipOriginal and scale<=1
            nativeGlyph.Size=UDim2.fromScale(scale,scale)
        elseif refreshClassic then
            refreshClassic()
        end
    end
    local mode=InputMode.WatchLayout(refresh)
    button.Destroying:Once(function() mode:Disconnect() end)
    refresh()
end

function View.Resolve(width: number, height: number)
    local requested=Controls.FramePx("Settings")
    local _,_,native=Controls.IconPresentation("Settings")
    local left, top=if native then 0 else Layout.SettingsLeft, if native then 0 else Layout.SettingsTop
    if native and requested==0 then
        local inset=Gui.TopbarInset
        requested=Layout.SettingsAutoSize(if inset then inset.Height else nil)
    end
    local hp=if requested>Layout.SettingsSize then Health.Current().screen else nil
    local healthWidth=if hp and hp.enabled then hp.width else nil
    local edge,debugLeft=Layout.Resolve(width,height,requested,healthWidth,left)
    return edge,debugLeft,left,top
end

function View.WatchGeometry(callback: () -> ())
    local hp=Health.Changed(callback)
    local inset=Gui:GetPropertyChangedSignal("TopbarInset"):Connect(callback)
    return {Disconnect=function() hp:Disconnect();inset:Disconnect() end}
end

function View.Resize(button: TextButton, width: number, height: number)
    local edge,_,left,top=View.Resolve(width,height)
    button.Position=Controls.Position("Settings",UDim2.fromOffset(left,top))
    button.Size=UDim2.fromOffset(edge,edge)
end
return table.freeze(View)
