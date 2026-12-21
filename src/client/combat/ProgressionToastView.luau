-- Toast rows share the real level/XP widget; no viewport polling.
local TextService=game:GetService("TextService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Items=require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Icons=require(script.Parent.Parent:WaitForChild("HudIcons"))
local Toast={TopGapPx=2}
local ROW_GAP=3
local anchorChanged=Instance.new("BindableEvent")
local stackAnchor: GuiObject?=nil
local stackGui: ScreenGui?=nil
local receiptHeight=0
local reflow

function Toast.Anchor(): GuiObject?
    local anchor,gui=stackAnchor,stackGui
    if anchor and gui and anchor.Parent and anchor.Visible and gui.Enabled
        and anchor.AbsoluteSize.X>0 and anchor.AbsoluteSize.Y>0 then return anchor end
    return nil
end

function Toast.WatchAnchor(callback: () -> ()): RBXScriptConnection
    return anchorChanged.Event:Connect(callback)
end

-- The acquisition overlay stays above modals. Occupy just its actual height
-- when it is anchored here, rather than coupling render layers or dropping a row.
function Toast.SetReceiptHeight(height: number)
    if receiptHeight==height then return end
    receiptHeight=height
    if reflow then reflow() end
end

local ICON_PX=24
local TEXT_HEIGHT=18
local GAP=5
local FONT=Enum.Font.GothamBold
local FONT_PX=14
local MEAL_GREEN=Color3.fromRGB(105,230,151)
local ALL_MEALS_GOLD=Color3.fromRGB(255,227,155)
local pending
local present

local function enqueue(text, duration, iconKey, allReady)
    if type(text)~="string" or text=="" or (not allReady and pending and pending.allReady) then return end
    pending={text=text,iconKey=iconKey,duration=duration,allReady=allReady,expiresAt=os.clock()+8}
    if present then present() end
end

function Toast.Show(text, seconds, itemId)
    local item=if type(itemId)=="number" and itemId>=1 and itemId<math.huge and itemId%1==0 then Items.Get(itemId) else nil
    enqueue(text,math.clamp(tonumber(seconds) or 3,1,12),item and item.iconKey,false)
end

function Toast.ShowAllMealsReady(text: string)
    enqueue(text,2,nil,true)
end

function Toast.Bind(anchor, gui, visibility)
    local group=Instance.new("Frame")
    group.Name="ProgressionToast"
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
    label.TextColor3=MEAL_GREEN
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
    local holdingAllReady=false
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
    end

    local function layoutStack()
        local top=if receiptHeight>0 then receiptHeight+ROW_GAP else 0
        group.Position=UDim2.new(.5,0,1,Toast.TopGapPx+top)
        local extra=top+(if group.Visible then group.Size.Y.Offset+Toast.TopGapPx else 0)
        visibility(extra>0,extra)
    end

    local function display()
        if not pending or not group.Parent or not anchor.Visible or not gui.Enabled then return end
        -- A single ready serving from another fire cannot cut the summary short.
        if holdingAllReady and not pending.allReady then return end
        local received=pending
        pending=nil
        if os.clock()>received.expiresAt then return end
        nonce+=1
        local ticket=nonce
        holdingAllReady=received.allReady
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
                    if group.Visible then layout();layoutStack() end
                end
                icon.Visible=sprite.IsLoaded
                imageWatch=sprite:GetPropertyChangedSignal("IsLoaded"):Connect(updateIcon)
            else
                canvas:Destroy()
            end
        end
        label.Text=received.text
        label.TextColor3=if received.allReady then ALL_MEALS_GOLD else MEAL_GREEN
        measured=math.ceil(TextService:GetTextSize(label.Text,FONT_PX,FONT,Vector2.new(1024,TEXT_HEIGHT)).X)
        layout()
        group.Visible=true
        layoutStack()
        task.delay(received.duration,function()
            if ticket~=nonce or not group.Parent then return end
            group.Visible=false
            holdingAllReady=false
            clearImageWatch()
            layoutStack()
            display()
        end)
    end
    present,reflow=display,layoutStack
    stackAnchor,stackGui=anchor,gui
    local function updateAnchor()
        display()
        anchorChanged:Fire()
    end
    local mounted=anchor:GetPropertyChangedSignal("Visible"):Connect(updateAnchor)
    local enabled=gui:GetPropertyChangedSignal("Enabled"):Connect(updateAnchor)
    local position=anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(function() anchorChanged:Fire() end)
    local size=anchor:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if group.Visible then layout();layoutStack() end
        anchorChanged:Fire()
    end)
    group.Destroying:Once(function()
        nonce+=1
        clearImageWatch()
        mounted:Disconnect()
        enabled:Disconnect()
        size:Disconnect()
        position:Disconnect()
        if present==display then
            present,reflow=nil,nil
            stackAnchor,stackGui=nil,nil
            visibility(false,0)
            anchorChanged:Fire()
        end
    end)
    layoutStack()
    updateAnchor()
end

return table.freeze(Toast)
