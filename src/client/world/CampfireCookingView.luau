-- Player-facing campfire book; the server supplies all recipes, amounts and availability.
local Ui = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("ShopUi"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcText"))

local View = {}
local COPY = {
    heading={"Cooking","Готовка"}, cook={"Cook","Приготовить"}, retry={"Refresh","Обновить"},
    unknown={"Unknown item","Неизвестный предмет"}, empty={"No recipes are available yet.","Пока нет доступных рецептов."},
    loading={"Loading recipes…","Загружаем рецепты…"},
    ready={"Choose a dish.","Выбери блюдо."}, cooking={"Cooking is underway.","Блюдо готовится."},
    meal_ready={"The dish is ready. Take it from the fire.","Блюдо готово. Забери его у костра."},
    cold={"Light the fire before cooking.","Сначала разожги костёр."},
    working={"Updating the queue…","Обновляем очередь…"},
    queued={"Added one serving to the queue.","В очередь добавлена порция."},
    prioritized={"Cooking priority changed.","Приоритет готовки изменён."},
    collected={"Ready food collected.","Готовое забрано."},
    collect={"Collect","Забрать"}, collect_all={"Collect all","Забрать всё"},
    inventory_full={"Your bag is full.","Инвентарь заполнен."},
    cooking_short={"Cooking","Готовится"}, paused_short={"Paused","На паузе"}, waiting_short={"Waiting","В очереди"},
    finished_short={"Ready","Готово"}, paused={"The queue will resume on a lit fire.","Очередь продолжится после розжига."},
    not_queued={"This dish is not queued.","Этого блюда нет в очереди."},
    not_complete={"The serving is not ready yet.","Порция ещё не готова."},
    refresh_required={"Refresh the recipes to continue.","Обнови рецепты, чтобы продолжить."},
    invalid_source={"This fire is no longer available.","Этот костёр больше недоступен."},
    out_of_range={"Move closer to the fire.","Подойди ближе к костру."},
    not_ready={"The fire is not ready for cooking yet.","Костёр пока не готов к готовке."},
    busy={"This fire is busy.","Костёр занят."},
    insufficient_ingredients={"Not enough ingredients.","Не хватает ингредиентов."},
    temporarily_unavailable={"Cooking is temporarily unavailable.","Готовка временно недоступна."},
    invalid_recipe={"This recipe is no longer available.","Этот рецепт больше недоступен."},
    not_owner={"You cannot cook at this fireplace.","Нельзя готовить в этом очаге."},
    rate_limited={"Wait a moment and try again.","Подожди немного и попробуй снова."},
    missing_short={"Need ingredients","Не хватает"},
    connection={"No confirmation. Refresh before trying again.","Нет подтверждения. Обнови список перед повтором."},
}
local ERROR = Color3.fromRGB(255,154,137)
local GREEN = Color3.fromRGB(62,157,94)
local PAUSED_GREEN = Color3.fromRGB(68,111,78)
local TRACK = Color3.fromRGB(26,41,31)
local PROGRESS_HEIGHT = 18
local PROGRESS_GAP = 7
local BUTTON_HEIGHT = 44

local function message(key)
    local pair=COPY[key] or COPY.temporarily_unavailable
    return Text.Phrase("cooking."..key,pair[if Language.Current()=="ru-ru" then 2 else 1])
end

local function label(row)
    return Text.Phrase(row.nameKey,if type(row.name)=="string" and row.name~="" then row.name else message("unknown"))
end

local function round(node,n)
    local corner=Instance.new("UICorner")
    corner.CornerRadius=UDim.new(0,n)
    corner.Parent=node
end

local function list(parent,padding)
    local layout=Instance.new("UIListLayout")
    layout.Padding=UDim.new(0,padding)
    layout.SortOrder=Enum.SortOrder.LayoutOrder
    layout.Parent=parent
end

function View.Create(playerGui,actions)
    local gui=Instance.new("ScreenGui")
    gui.Name="Game1CampfireCooking"
    gui.DisplayOrder=96
    gui.ResetOnSpawn=false
    gui.ScreenInsets=Enum.ScreenInsets.DeviceSafeInsets
    gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling

    local overlay=Ui.frame(gui,"CookingBackdrop",Color3.new(0,0,0))
    overlay.BackgroundTransparency=.45
    overlay.Size=UDim2.fromScale(1,1)
    overlay.Active=true
    local card=Ui.frame(gui,"CookingWindow",Ui.Background)
    card.AnchorPoint=Vector2.new(.5,.5)
    card.Position=UDim2.fromScale(.5,.5)
    card.Size=UDim2.new(1,-20,1,-24)
    card.Active=true
    card.ClipsDescendants=true
    round(card,12)
    Ui.border(card)
    local limit=Instance.new("UISizeConstraint")
    limit.MaxSize=Vector2.new(680,520)
    limit.Parent=card

    local heading=Ui.text(card,"",21,Ui.BrightGold,true)
    heading.Name="Heading"
    heading.Position=UDim2.fromOffset(13,0)
    heading.Size=UDim2.new(1,-63,0,48)
    Text.Manual(heading)
    local close=Ui.button(card,"Close","×")
    close.Size=UDim2.fromOffset(42,40)
    close.Position=UDim2.new(1,-47,0,4)
    close.TextSize=24
    round(close,6)
    close.Activated:Connect(actions.Close)

    local scroll=Ui.scroll(card,"CookingRecipes",true)
    scroll.Position=UDim2.fromOffset(5,48)
    scroll.Size=UDim2.new(1,-10,1,-103)
    list(scroll,6)
    local footer=Ui.frame(card,"CookingFooter",Ui.Surface)
    footer.Position=UDim2.new(0,0,1,-50)
    footer.Size=UDim2.new(1,0,0,50)
    local status=Ui.text(footer,"",13,Ui.Muted,true)
    status.Name="CookingStatus"
    status.Position=UDim2.fromOffset(9,3)
    status.TextWrapped=true
    status.TextTruncate=Enum.TextTruncate.None
    Text.Manual(status)
    local retry=Ui.button(footer,"Refresh","")
    local collectAll=Ui.button(footer,"CollectAll","")
    retry.Size=UDim2.fromOffset(86,BUTTON_HEIGHT)
    collectAll.Size=UDim2.fromOffset(96,BUTTON_HEIGHT)
    for _,button in ipairs({retry,collectAll}) do
        button.TextSize=13
        button.TextWrapped=true
        round(button,5)
        Text.Manual(button)
    end
    retry.Activated:Connect(function() if retry.Interactable then actions.Refresh() end end)
    collectAll.Activated:Connect(function() if collectAll.Interactable then actions.CollectAll() end end)

    local function layoutFooter()
        local width=card.AbsoluteSize.X
        if width<=0 then width=math.max(1,math.min(680,gui.AbsoluteSize.X-20)) end
        local compact=width<340
        local height=if compact then 80 else 52
        local y=if compact then 31 else 4
        footer.Position=UDim2.new(0,0,1,-height)
        footer.Size=UDim2.new(1,0,0,height)
        scroll.Size=UDim2.new(1,-10,1,-53-height)
        status.Size=UDim2.new(1,if compact then -18 else -210,0,if compact then 25 else height-6)
        retry.Position=UDim2.new(1,-193,0,y)
        collectAll.Position=UDim2.new(1,-101,0,y)
    end
    layoutFooter()

    local rows={}
    local statusKey,pending,failure,allowRetry="loading",true,false,false
    local canCook,actionable=false,false
    local ticking=nil
    local serverNow=0

    local function layout()
        local width=scroll.AbsoluteSize.X
        if width<=0 then width=math.max(1,math.min(670,gui.AbsoluteSize.X-30)) end
        local usable=math.max(1,math.floor(width)-2*Ui.ScrollGutter-5)
        local compact=usable<410
        local buttonWidth=if compact then 88 else 112
        local dishWidth=if compact then math.min(100,math.max(60,math.floor(usable*.31))) else 176
        local middle=math.max(1,usable-dishWidth-buttonWidth-24)
        local cell=if compact then 34 else 43
        local height=if compact then 42 else 52
        local columns=math.max(1,math.floor((middle+3)/(cell+3)))
        for _, row in ipairs(rows) do
            local stack=math.max(1,math.ceil(row.count/columns))
            local rowHeight=math.max(if compact then 76 else 68,stack*(height+3)-3+12)
            if row.collect.Visible then rowHeight=math.max(rowHeight,2*BUTTON_HEIGHT+14) end
            local progressLane=if row.progress.Visible then PROGRESS_HEIGHT+PROGRESS_GAP else 0
            row.node.Size=UDim2.fromOffset(usable,rowHeight+progressLane)
            row.progress.Position=UDim2.fromOffset(6,rowHeight)
            row.progress.Size=UDim2.fromOffset(math.max(1,usable-12),PROGRESS_HEIGHT)
            row.dish.Position=UDim2.fromOffset(6,5)
            row.dish.Size=UDim2.fromOffset(dishWidth,rowHeight-10)
            if compact then
                row.dishIcon.AnchorPoint=Vector2.new(.5,0)
                row.dishIcon.Position=UDim2.new(.5,0,0,1)
                row.name.TextXAlignment=Enum.TextXAlignment.Center
                row.name.Position=UDim2.fromOffset(1,35)
                row.name.Size=UDim2.new(1,-2,0,math.min(35,rowHeight-39))
            else
                row.dishIcon.AnchorPoint=Vector2.new(0,.5)
                row.dishIcon.Position=UDim2.new(0,0,.5,0)
                row.name.TextXAlignment=Enum.TextXAlignment.Left
                row.name.Position=UDim2.fromOffset(42,0)
                row.name.Size=UDim2.new(1,-44,1,0)
            end
            row.ingredients.Position=UDim2.fromOffset(dishWidth+12,math.floor((rowHeight-stack*(height+3)+3)/2))
            row.ingredients.Size=UDim2.fromOffset(middle,stack*(height+3)-3)
            row.grid.FillDirectionMaxCells=columns
            row.grid.CellSize=UDim2.fromOffset(math.min(cell,middle),height)
            local centre=math.floor(rowHeight/2)
            row.cook.Size=UDim2.fromOffset(buttonWidth,BUTTON_HEIGHT)
            row.cook.Position=UDim2.new(1,-6,0,centre-(if row.collect.Visible then 24 else 0))
            row.collect.Size=row.cook.Size
            row.collect.Position=UDim2.new(1,-6,0,centre+24)
        end
    end

    local function available(button,enabled)
        button.Interactable=enabled
        button.Active=enabled
        button.Selectable=enabled
        button.AutoButtonColor=enabled
    end

    local function paintProgress(row,now)
        local q=row.recipe.queue
        if not q then return end
        local remaining=if q.activeEndsAt then q.activeEndsAt-now else q.remainingSeconds
        local fraction=if q.completed==q.total then 1 else math.clamp(1-remaining/q.unitSeconds,0,1)
        if row.progressFraction~=fraction then
            row.progressFraction=fraction
            row.fill.Size=UDim2.fromScale(fraction,1)
        end
    end

    local function paintState()
        heading.Text=message("heading")
        status.Text=message(statusKey)
        status.TextColor3=if failure then ERROR else Ui.Muted
        retry.Text=message("retry")
        available(retry,allowRetry and not pending)
        retry.TextColor3=if retry.Interactable then Ui.Accent else Ui.Muted
        collectAll.Text=message("collect_all")
        local hasReady=false
        ticking=nil
        for _,row in ipairs(rows) do
            local recipe=row.recipe
            local canSend=actionable and not pending
            local buy=canSend and canCook and not recipe.missing
            local q=recipe.queue
            local ready=if q then q.ready else 0
            hasReady=hasReady or ready>0
            local active=q~=nil and q.activeEndsAt~=nil
            local priority=canSend and canCook and q~=nil and not active and q.completed<q.total
            row.name.Text=label(recipe.result)
            for i, tile in ipairs(row.tiles) do
                local entry=recipe.ingredients[i]
                local enough=entry.owned>=entry.count
                tile.caption.Text=label(entry)
                tile.units.Text=if enough then "×"..entry.count else tostring(entry.owned).."/"..entry.count
                tile.units.TextColor3=if enough then Ui.BrightGold else ERROR
            end
            available(row.cook,buy)
            row.cook.BackgroundColor3=if buy then Ui.Selected else Ui.Raised
            row.cook.TextColor3=if buy then Ui.BrightGold else Ui.Muted
            row.cook.Text=message(if canCook and recipe.missing then "missing_short" else "cook")
            available(row.collect,canSend and ready>0)
            row.collect.Visible=ready>0
            row.collect.Text=if ready>1 then message("collect").." ×"..ready else message("collect")
            available(row.dish,priority)
            row.dish.BackgroundTransparency=if active then .28 elseif priority then .12 else 1
            row.dish.BackgroundColor3=if active then TRACK else Ui.Raised
            row.progress.Visible=q~=nil
            if q then
                row.counter.Text=tostring(math.min(q.total,q.completed+1)).."/"..tostring(q.total)
                row.progressStatus.Text=message(if q.completed==q.total then "finished_short"
                    elseif active then "cooking_short"
                    elseif not canCook or q.remainingSeconds<q.unitSeconds then "paused_short" else "waiting_short")
                row.fill.BackgroundColor3=if active or q.completed==q.total then GREEN else PAUSED_GREEN
                paintProgress(row,serverNow)
                if active then ticking=row end
            end
        end
        available(collectAll,actionable and not pending and hasReady)
        collectAll.BackgroundColor3=if collectAll.Interactable then Ui.Selected else Ui.Raised
        collectAll.TextColor3=if collectAll.Interactable then Ui.BrightGold else Ui.Muted
    end

    local function sameTemplate(a,b)
        return a.itemId==b.itemId and a.iconKey==b.iconKey and a.count==b.count
    end

    local function matches(newRows)
        if #rows~=#newRows then return false end
        for i,recipe in ipairs(newRows) do
            local old=rows[i].recipe
            if recipe.id~=old.id or not sameTemplate(recipe.result,old.result)
                or #recipe.ingredients~=#old.ingredients then return false end
            for j,item in ipairs(recipe.ingredients) do
                if not sameTemplate(item,old.ingredients[j]) then return false end
            end
        end
        return true
    end

    local function render(newRows)
        local stable=matches(newRows)
        if stable then
            for i,row in ipairs(rows) do row.recipe=newRows[i] end
            paintState()
            layout()
            return
        end
        for _,row in ipairs(rows) do row.node:Destroy() end
        table.clear(rows)
        for index, recipe in ipairs(newRows) do
            local node=Ui.frame(scroll,"Recipe_"..recipe.id,Ui.Surface)
            node.LayoutOrder=index
            round(node,7)
            -- Icon and title are one touch/gamepad/mouse target, never a click proxy.
            local dish=Ui.button(node,"Dish","")
            round(dish,5)
            dish.Activated:Connect(function()
                if dish.Interactable then actions.Prioritize(recipe.id) end
            end)
            local dishIcon=Ui.icon(dish,recipe.result.iconKey or "",34,1,3)
            local name=Ui.text(dish,label(recipe.result),14,Ui.Ink,true)
            name.Name="DishName"
            name.TextWrapped=true
            Text.Manual(name)
            local ingredients=Ui.frame(node,"Ingredients")
            local grid=Instance.new("UIGridLayout")
            grid.CellPadding=UDim2.fromOffset(3,3)
            grid.SortOrder=Enum.SortOrder.LayoutOrder
            grid.Parent=ingredients
            local tiles={}
            for order, entry in ipairs(recipe.ingredients) do
                local tile=Ui.frame(ingredients,"Ingredient_"..entry.itemId)
                tile.LayoutOrder=order
                local icon=Ui.icon(tile,entry.iconKey or "",25,1)
                icon.AnchorPoint=Vector2.new(.5,0)
                icon.Position=UDim2.new(.5,0,0,1)
                local caption=Ui.text(tile,label(entry),10,Ui.Muted)
                caption.Name="IngredientName"
                caption.Position=UDim2.fromOffset(0,27)
                caption.Size=UDim2.new(1,0,0,12)
                caption.TextXAlignment=Enum.TextXAlignment.Center
                Text.Manual(caption)
                local units=Ui.text(tile,"",11,Ui.BrightGold,true)
                table.insert(tiles,{caption=caption,units=units})
                units.Name="RequiredCount"
                units.TextXAlignment=Enum.TextXAlignment.Center
                units.TextScaled=true
                local fit=Instance.new("UITextSizeConstraint")
                fit.MaxTextSize=12
                fit.Parent=units
                units.Position=UDim2.new(0,0,1,-13)
                units.Size=UDim2.new(1,0,0,13)
                -- Compact rows leave the full lane for icons/counts.
                tile:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
                    caption.Visible=tile.AbsoluteSize.Y>=48
                end)
                caption.Visible=false
            end
            local cook=Ui.button(node,"Cook","")
            cook.AnchorPoint=Vector2.new(1,.5)
            cook.TextWrapped=true
            Text.Manual(cook)
            round(cook,5)
            cook.Activated:Connect(function()
                if cook.Interactable then actions.Cook(recipe.id) end
            end)
            local collect=Ui.button(node,"Collect","")
            collect.AnchorPoint=cook.AnchorPoint
            collect.TextWrapped=true
            Text.Manual(collect)
            round(collect,5)
            collect.Activated:Connect(function()
                if collect.Interactable then actions.Collect(recipe.id) end
            end)
            local progress=Ui.frame(node,"QueueProgress",TRACK)
            progress.ClipsDescendants=true
            round(progress,5)
            local fill=Ui.frame(progress,"Fill",GREEN)
            fill.Size=UDim2.fromScale(0,1)
            round(fill,5)
            local counter=Ui.text(progress,"",12,Ui.Ink,true)
            counter.Name="QueueCount"
            counter.Position=UDim2.fromOffset(6,0)
            counter.Size=UDim2.new(.5,-6,1,0)
            local progressStatus=Ui.text(progress,"",11,Ui.Ink)
            progressStatus.Name="QueueState"
            progressStatus.Position=UDim2.new(.5,0,0,0)
            progressStatus.Size=UDim2.new(.5,-6,1,0)
            progressStatus.TextXAlignment=Enum.TextXAlignment.Right
            table.insert(rows,{node=node,dish=dish,dishIcon=dishIcon,name=name,ingredients=ingredients,tiles=tiles,
                grid=grid,cook=cook,collect=collect,progress=progress,fill=fill,counter=counter,
                progressStatus=progressStatus,count=#recipe.ingredients,recipe=recipe})
        end
        paintState()
        layout()
    end

    local fit=scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local footerFit=card:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutFooter)
    local locale=Language.Changed:Connect(paintState)
    gui.Destroying:Once(function() fit:Disconnect();footerFit:Disconnect();locale:Disconnect() end)

    return {
        Gui=gui,
        Mount=function() gui.Parent=playerGui end,
        Set=function(newRows, newCanCook, notice, waiting, errorShown, canRetry, fresh)
            canCook,statusKey,pending,failure,allowRetry,actionable=newCanCook,notice,waiting,errorShown,canRetry,fresh
            if newRows then render(newRows) else paintState();layout() end
        end,
        Tick=function(now)
            serverNow=now
            if ticking then paintProgress(ticking,now) end
        end,
    }
end

return table.freeze(View)

