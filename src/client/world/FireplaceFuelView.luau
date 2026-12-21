-- Embedded fuel view: stepper/input presentation only, no world or transport ownership.
local Input = game:GetService("UserInputService")
local Ui = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("ShopUi"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcText"))

local View = {Height=144}
local GOLD = Ui.BrightGold
local COPY = {
    back={"Back","Назад"}, add={"Add","Закинуть"}, all={"Add all","Закинуть всё"},
    duration={"Burn after adding: ","Горение после: "}, stock={"Wood available: ","Всего есть: "},
    loading={"Checking wood…","Проверяем дрова…"}, adding={"Adding wood…","Добавляем дрова…"},
    success={"Wood added","Дрова добавлены"}, retry={"Refresh","Обновить"},
    invalid_quantity={"Enter a positive quantity","Укажи количество дров"},
    insufficient_fuel={"Not enough wood","Не хватает дров"},
    busy={"The fire is busy. Try again.","Костёр занят. Попробуй ещё раз."},
    rate_limited={"Wait a moment and retry","Подожди и попробуй снова"},
    temporarily_unavailable={"Firewood unavailable","Дрова временно недоступны"},
    fuel_asset_unavailable={"Firewood model unavailable","Модель дров недоступна"},
    not_owner={"This fireplace isn't yours","Это не твой камин"},
    out_of_range={"Move closer","Подойди ближе"},
    invalid_source={"Fire is no longer available","Костёр недоступен"},
    connection={"No confirmation. Refresh.","Нет подтверждения. Обнови данные."},
}

local function phrase(key)
    local pair=COPY[key] or COPY.temporarily_unavailable
    return Text.Phrase("fireplace.fuel."..key,pair[if Language.Current()=="ru-ru" then 2 else 1])
end

local function rounded(gui,n)
    local corner = Instance.new("UICorner")
    corner.CornerRadius=UDim.new(0,n)
    corner.Parent=gui
end

local function duration(amount)
    local whole=math.max(0,math.ceil(amount))
    local hours=math.floor(whole/3600)
    local minutes=math.floor(whole%3600/60)
    if hours>0 then return string.format("%d:%02d:%02d",hours,minutes,whole%60) end
    return string.format("%d:%02d",minutes,whole%60)
end

local function isPointer(input)
    return input and (input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1)
end

function View.Create(parent,actions)
    local pane=Ui.scroll(parent,"FuelDetails")
    pane.Size=UDim2.fromScale(1,1)
    pane.AutomaticCanvasSize=Enum.AutomaticSize.None
    pane.CanvasSize=UDim2.fromOffset(0,View.Height)
    pane.Visible=false
    pane.ScrollingEnabled=false

    local iconTray=Ui.frame(pane,"WoodIcon")
    iconTray.Size=UDim2.fromOffset(40,42)
    local icon=Ui.itemIcon(iconTray,"wood",36)
    icon.Position=UDim2.fromOffset(0,3)

    local minus=Ui.button(pane,"Decrease","−")
    local plus=Ui.button(pane,"Increase","+")
    local amount=Instance.new("TextBox")
    amount.Name="Quantity"
    amount.ClearTextOnFocus=false
    amount.Text="0"
    amount.TextSize=18
    amount.Font=Enum.Font.GothamBold
    amount.TextColor3=GOLD
    amount.BackgroundColor3=Ui.Background
    amount.BorderSizePixel=0
    amount.Position=UDim2.fromOffset(92,0)
    amount.Size=UDim2.new(1,-140,0,44)
    amount.Parent=pane
    minus.Position=UDim2.fromOffset(44,0)
    plus.Position=UDim2.new(1,-44,0,0)
    for _,button in ipairs({minus,plus}) do
        button.TextSize=22
        button.Size=UDim2.fromOffset(44,44)
    end
    for _,node in ipairs({minus,amount,plus}) do rounded(node,5);Text.Manual(node) end

    local summary=Ui.text(pane,"",13,GOLD,true)
    summary.Name="ProjectedBurn"
    summary.Position=UDim2.fromOffset(0,47)
    summary.Size=UDim2.new(1,0,0,18)
    local stock=Ui.text(pane,"",13,GOLD,true)
    stock.Name="Stock"
    stock.Position=UDim2.fromOffset(0,65)
    stock.Size=UDim2.new(1,0,0,18)
    local status=Ui.text(pane,"",11,GOLD,true)
    status.Name="FuelNotice"
    status.Position=UDim2.fromOffset(0,83)
    status.Size=UDim2.new(1,0,0,15)
    for _,label in ipairs({summary,stock,status}) do Text.Manual(label) end

    local back=Ui.button(pane,"Back","")
    local add=Ui.button(pane,"Add","")
    local all=Ui.button(pane,"AddAll","")
    back.Position=UDim2.fromOffset(0,100)
    back.Size=UDim2.new(.28,-4,0,44)
    add.Position=UDim2.new(.28,0,0,100)
    add.Size=UDim2.new(.34,-4,0,44)
    all.Position=UDim2.new(.62,0,0,100)
    all.Size=UDim2.new(.38,0,0,44)
    for _,button in ipairs({back,add,all}) do
        button.TextSize=12
        button.TextWrapped=true
        rounded(button,5)
        Text.Manual(button)
    end

    local data,qty,notice,working,ambiguous=nil,0,"loading",true,false
    local now=0
    local holding,repeatAt,connections
    local clock=0

    local function release()
        holding=nil
        if not connections then return end
        for _, connection in ipairs(connections) do connection:Disconnect() end
        connections=nil
    end

    local function enabled(button,value)
        button.Interactable=value
        button.Active=value
        button.Selectable=value
        button.AutoButtonColor=value
        button.TextColor3=GOLD
        button.TextTransparency=if value then 0 else .42
    end

    local function updateTime()
        if not data then summary.Text=phrase("duration").."—";return end
        local left=if data.burning then math.max(0,data.remainingSeconds-math.max(0,now-data.syncedAt)) else 0
        local caption=phrase("duration")..duration(left+qty*data.secondsPerWood)
        if summary.Text~=caption then summary.Text=caption end
    end

    local function repaint()
        if not amount:IsFocused() then amount.Text=tostring(qty) end
        local canAdjust=data~=nil and not working and not ambiguous and data.canAdd
        amount.TextEditable=canAdjust
        enabled(minus,canAdjust and qty>0)
        enabled(plus,canAdjust and qty<data.available)
        enabled(add,not working and (ambiguous or canAdjust and qty>0 and qty<=data.available))
        enabled(all,canAdjust and data.available>0)
        add.Text=if ambiguous then phrase("retry") else phrase("add").." "..tostring(qty)
        add.BackgroundColor3=if add.Interactable then Ui.Selected else Ui.Raised
        all.Text=phrase("all")
        back.Text=phrase("back")
        back.TextColor3=GOLD
        stock.Text=phrase("stock")..(if data then tostring(data.available) else "—")
        status.Text=if notice then phrase(notice) else ""
        updateTime()
    end

    local function updateQuantity(value)
        qty=if data then math.clamp(value,0,data.available) else 0
        repaint()
    end

    local function commitText()
        local value=amount.Text:match("^%s*(%d+)%s*$")
        local parsed=value and tonumber(value)
        updateQuantity(if parsed and parsed<math.huge then parsed else 0)
    end

    amount:GetPropertyChangedSignal("Text"):Connect(function()
        if amount:IsFocused() and amount.TextEditable and actions.Valid() then commitText() end
    end)

    local function press(button,direction,input)
        if holding or not button.Interactable or not isPointer(input) then return end
        if not actions.Valid() then return end
        if amount:IsFocused() then amount:ReleaseFocus(false) end
        updateQuantity(qty+direction)
        if not button.Interactable then return end
        holding={input=input,direction=direction,button=button}
        repeatAt=clock+.38
        local function checkState()
            if input.UserInputState==Enum.UserInputState.End or input.UserInputState==Enum.UserInputState.Cancel then release() end
        end
        connections={
            input:GetPropertyChangedSignal("UserInputState"):Connect(checkState),
            Input.InputEnded:Connect(function(ended)
                if ended==input or input.UserInputType==Enum.UserInputType.MouseButton1 and
                    ended.UserInputType==Enum.UserInputType.MouseButton1 then release() end
            end),
            Input.WindowFocusReleased:Connect(release),
        }
        checkState()
    end

    local function stepper(button,direction)
        button.InputBegan:Connect(function(input) press(button,direction,input) end)
        button.Activated:Connect(function(input)
            -- Touch/mouse stepped on press; Activated also arrives on release.
            if not isPointer(input) and button.Interactable and actions.Valid() then updateQuantity(qty+direction) end
        end)
    end
    stepper(minus,-1);stepper(plus,1)
    amount.FocusLost:Connect(function()
        if amount.TextEditable and actions.Valid() then commitText() else repaint() end
    end)
    back.Activated:Connect(actions.Back)
    add.Activated:Connect(function()
        if not add.Interactable or not actions.Valid() then return end
        if ambiguous then actions.Refresh();return end
        commitText()
        if add.Interactable and qty>0 then actions.Add(qty) end
    end)
    all.Activated:Connect(function() if all.Interactable and actions.Valid() then actions.Add("all") end end)

    local function resize()
        local size=pane.AbsoluteWindowSize
        local height=if size then size.Y else pane.AbsoluteSize.Y
        pane.ScrollingEnabled=height>0 and height<View.Height
    end
    local fit=pane:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    local locale=Language.Changed:Connect(function() if pane.Visible then repaint() end end)
    pane.Destroying:Once(function() release();fit:Disconnect();locale:Disconnect() end)
    return {
        Node=pane,
        Show=function()
            release()
            data,qty,notice,working,ambiguous=nil,0,"loading",true,false
            pane.CanvasPosition=Vector2.new(0,0)
            pane.Visible=true
            repaint();resize()
        end,
        Hide=function()
            release()
            pane.Visible=false
            if amount:IsFocused() then amount:ReleaseFocus(false) end
        end,
        Render=function(update,phase,errorMessage,recommendation)
            release()
            if update then
                data=update
                -- A refresh changes stock, not the user's selected quantity.
                -- Only explicit adjustments and the initial recommendation clamp it.
                if recommendation then qty=data.recommended end
            end
            if amount:IsFocused() then amount:ReleaseFocus(false) end
            notice,working,ambiguous=errorMessage,phase=="pending",phase=="recovery"
            repaint()
        end,
        Tick=function(dt,at)
            clock+=dt;now=at
            if holding then
                if not actions.Valid() or not holding.button.Interactable then release()
                elseif clock>=repeatAt then updateQuantity(qty+holding.direction);repeatAt=clock+.10 end
            end
            updateTime()
        end,
    }
end

return table.freeze(View)
