-- One short message attached to the real level/XP widget; no viewport polling.
local TextService=game:GetService("TextService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Items=require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Icons=require(script.Parent.Parent:WaitForChild("HudIcons"))
local Toast={}
local ICON_PX=24
local TEXT_HEIGHT=18
local GAP=5
local FONT=Enum.Font.GothamBold
local FONT_PX=14
local pending
local present

function Toast.Show(text, seconds, itemId)
    if type(text)~="string" or text=="" then return end
    local item=if type(itemId)=="number" and itemId>=1 and itemId<math.huge and itemId%1==0 then Items.Get(itemId) else nil
    pending={text=text,iconKey=item and item.iconKey,duration=math.clamp(tonumber(seconds) or 3,1,12),expiresAt=os.clock()+8}
    if present then present() end
end

function Toast.Bind(anchor, gui, visibility)
    local group=Instance.new("Frame")
    group.Name="ProgressionToast"
    group.Position=UDim2.new(.5,0,1,2)
    group.AnchorPoint=Vector2.new(.5,0)
    group.BackgroundTransparency=1
    group.Active=false
    group.Visible=false
    group.ZIndex=anchor.ZIndex+1
    group:SetAttribute("WorldInputPassthrough",true)
    group.Parent=anchor

    local label=Instance.new("TextLabel")
    label.Name="Message"
    label.BackgroundTransparency=1
    label.TextColor3=Color3.fromRGB(105,230,151)
    label.TextStrokeColor3=Color3.fromRGB(0,0,0)
    label.TextStrokeTransparency=.2
    label.Font=FONT
    label.TextSize=FONT_PX
    label.TextTruncate=Enum.TextTruncate.AtEnd
    label.Active=false
    label.Selectable=false
    label.AutoLocalize=false
    label.ZIndex=group.ZIndex
    label.Parent=group

    local icon=Instance.new("Frame")
    icon.Name="DishIcon"
    icon.Size=UDim2.fromOffset(ICON_PX,ICON_PX)
    icon.BackgroundTransparency=1
    icon.Active=false
    icon.Visible=false
    icon.ZIndex=group.ZIndex
    icon.Parent=group

    local nonce=0
    local measured=0
    local imageWatch
    local function clearImageWatch()
        if imageWatch then imageWatch:Disconnect();imageWatch=nil end
    end
    local function layout()
        local extra=if icon.Visible then ICON_PX+GAP else 0
        local available=anchor.AbsoluteSize.X
        local labelWidth=if available>extra then math.min(measured,available-extra) else measured
        local height=if icon.Visible then ICON_PX else TEXT_HEIGHT
        group.Size=UDim2.fromOffset(labelWidth+extra,height)
        label.Size=UDim2.fromOffset(labelWidth,height)
        icon.Position=UDim2.fromOffset(labelWidth+GAP,0)
        return height+2
    end

    local function display()
        if not pending or not group.Parent or not anchor.Visible or not gui.Enabled then return end
        local received=pending
        pending=nil
        if os.clock()>received.expiresAt then return end
        nonce+=1
        local ticket=nonce
        clearImageWatch()
        local previous=icon:FindFirstChild("HudIcon")
        if previous then previous:Destroy() end
        icon.Visible=false
        if type(received.iconKey)=="string" and Icons.Has(received.iconKey) then
            local _, canvas=Icons.Mount(icon,received.iconKey,nil,1)
            if Icons.RoundAtlasImage(canvas,2) then
                local sprite=canvas:FindFirstChild("AtlasSprite")
                local function updateIcon()
                    -- During loading keep the same text-only fallback, not an
                    -- empty box or the atlas's diagnostic art-key caption.
                    icon.Visible=sprite.IsLoaded
                    if group.Visible then visibility(true,layout()) end
                end
                icon.Visible=sprite.IsLoaded
                imageWatch=sprite:GetPropertyChangedSignal("IsLoaded"):Connect(updateIcon)
            else
                canvas:Destroy()
            end
        end
        label.Text=received.text
        measured=math.ceil(TextService:GetTextSize(label.Text,FONT_PX,FONT,Vector2.new(1024,TEXT_HEIGHT)).X)
        local height=layout()
        group.Visible=true
        visibility(true,height)
        task.delay(received.duration,function()
            if ticket~=nonce or not group.Parent then return end
            group.Visible=false
            clearImageWatch()
            visibility(false,0)
        end)
    end
    present=display
    local mounted=anchor:GetPropertyChangedSignal("Visible"):Connect(display)
    local enabled=gui:GetPropertyChangedSignal("Enabled"):Connect(display)
    local size=anchor:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if group.Visible then layout() end
    end)
    group.Destroying:Once(function()
        nonce+=1
        clearImageWatch()
        mounted:Disconnect()
        enabled:Disconnect()
        size:Disconnect()
        if present==display then present=nil;visibility(false,0) end
    end)
    display()
end

return table.freeze(Toast)
