-- The player-facing journal. Server summaries and details are never writable here.
local client=script.Parent.Parent
local Language=require(client:WaitForChild("localization"):WaitForChild("LanguageState"))
local InputMode=require(client:WaitForChild("UiInputMode"))
local Controls=require(client:WaitForChild("HudControlView"))
local HeaderDrag=require(client:WaitForChild("WindowHeaderDrag"))
local Ui=require(script.Parent:WaitForChild("ShopUi"))
local Copy=require(script.Parent:WaitForChild("QuestJournalCopy"))
local Window={}

local function corner(gui, radius)
    local rounded=Instance.new("UICorner")
    rounded.CornerRadius=UDim.new(0,radius)
    rounded.Parent=gui
end
local function list(parent,gap)
    local layout=Instance.new("UIListLayout")
    layout.SortOrder=Enum.SortOrder.LayoutOrder
    layout.Padding=UDim.new(0,gap)
    layout.Parent=parent
end
local function padding(parent,x,y)
    local pad=Instance.new("UIPadding")
    pad.PaddingLeft,pad.PaddingRight=UDim.new(0,x),UDim.new(0,x)
    pad.PaddingTop,pad.PaddingBottom=UDim.new(0,y),UDim.new(0,y)
    pad.Parent=parent
end
local function auto(widget,minimum)
    widget.Size=UDim2.new(1,0,0,minimum or 0)
    widget.AutomaticSize=Enum.AutomaticSize.Y
    return widget
end
local function paragraph(parent,name,value,size,color,bold,order)
    local widget=auto(Ui.text(parent,value,size,color,bold))
    widget.Name,widget.LayoutOrder=name,order or 0
    widget.TextWrapped=true
    widget.TextTruncate=Enum.TextTruncate.None
    widget.RichText=false
    return widget
end
local function button(parent,name,text,order)
    local widget=auto(Ui.button(parent,name,text),38)
    widget.TextWrapped=true
    widget.LayoutOrder=order
    corner(widget,6)
    return widget
end
local function itemRows(parent,name,rows,order)
    for i, row in ipairs(rows) do
        local display,slug=Copy.Item(row.itemId)
        local info=auto(Ui.frame(parent,name.."_"..i),30)
        info.LayoutOrder=order+i
        Ui.itemIcon(info,slug,27).Position=UDim2.fromOffset(0,1)
        local label=paragraph(info,"Name",display.." ×"..tostring(row.count),14,Ui.Accent,true)
        label.Position=UDim2.fromOffset(35,0)
        label.Size=UDim2.new(1,-35,0,29)
    end
    return order+#rows
end
local function objectiveLine(step,index,total)
    local marker=if step.status=="completed" then "✓" elseif step.status=="active" then "▸" else "·"
    local prefix=marker.."  "..(if total>1 then tostring(index)..". " else "")
    local base=prefix..Copy.Objective(step)
    if type(step.items)=="table" then
        local lines={base}
        for _, row in ipairs(step.items) do
            local item=Copy.Item(row.itemId)
            table.insert(lines,"     "..item.."  "..Copy.Count(row.current,row.count))
        end
        return table.concat(lines,"\n")
    end
    return prefix..Copy.Goal(step)
end

function Window.Create(playerGui,remembered,actions)
    local gui=Instance.new("ScreenGui")
    gui.Name="Game1QuestJournal"
    gui.DisplayOrder=1040 -- Above the open bag (1000); below confirmed reward announces.
    gui.ResetOnSpawn=false
    gui.ScreenInsets=Enum.ScreenInsets.DeviceSafeInsets
    gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
    gui.Parent=playerGui

    local overlay=Ui.frame(gui,"JournalBackdrop",Color3.new(0,0,0))
    overlay.BackgroundTransparency=.45
    overlay.Size=UDim2.fromScale(1,1)
    overlay.Active=false
    overlay.Interactable=false
    overlay:SetAttribute("WorldInputPassthrough",true)
    local card=Ui.frame(gui,"JournalWindow",Ui.Background)
    card.AnchorPoint=Vector2.new(.5,.5)
    card.Position=UDim2.fromScale(.5,.5)
    card.Size=UDim2.new(1,-24,.86,0)
    card.Active=true
    corner(card,12)
    Ui.border(card)
    local limit=Instance.new("UISizeConstraint")
    limit.MaxSize=Vector2.new(570,640)
    limit.Parent=card

    local badge=Ui.icon(card,"QuestToggle",32)
    badge.Name,badge.Position="JournalIcon",UDim2.fromOffset(13,10)
    local heading=Ui.text(card,"",23,Ui.Accent,true)
    heading.Name,heading.Position,heading.Size="JournalHeading",UDim2.fromOffset(52,0),UDim2.new(1,-100,0,52)
    local header=Ui.frame(card,"JournalDragHeader")
    header.Size=UDim2.new(1,-50,0,52)
    header.ZIndex=2
    local close=Ui.button(card,"Close","×")
    close.Size,close.Position=UDim2.fromOffset(40,40),UDim2.new(1,-45,0,6)
    close.BackgroundTransparency=1
    corner(close,6)
    local closeRim=Instance.new("UIStroke")
    closeRim.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
    closeRim.Color=Ui.Accent;closeRim.Thickness=1;closeRim.Parent=close
    close.TextSize=24
    close.ZIndex=3
    close.Activated:Connect(function() gui:Destroy() end)

    local home=card.Position
    local touch=InputMode.IsTouchLayout()
    gui.ClipToDeviceSafeArea=not touch
    if touch and remembered and HeaderDrag.ProgressionTop(gui) then remembered.x,remembered.y=nil,nil end
    local refit=HeaderDrag.Bind(header,card,gui,home,remembered,touch,{alignProgression=true})
    local function layout()
        local mobile=InputMode.IsTouchLayout()
        local top=if mobile then HeaderDrag.ProgressionTop(gui) else nil
        close.Position=UDim2.new(1,-45,0,if mobile then -42 else 6)
        card.Size=if top then UDim2.new(1,-24,0,math.max(1,math.min(gui.AbsoluteSize.Y*.86,gui.AbsoluteSize.Y-top-6))) else UDim2.new(1,-24,.86,0)
        refit(home,mobile)
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    layout()
    local layoutWatch=InputMode.WatchLayout(function()
        local mobile=InputMode.IsTouchLayout()
        gui.ClipToDeviceSafeArea=not mobile
        layout()
    end)

    local scroll=Ui.scroll(card,"JournalScroll")
    scroll.Position,scroll.Size=UDim2.fromOffset(12,56),UDim2.new(1,-24,1,-64)
    local entries=auto(Ui.frame(scroll,"JournalEntries"))
    local function drawDetails(parent,detail)
        local order=0
        if type(detail.description)=="string" and detail.description:find("%S") then
            paragraph(parent,"Description",detail.description,15,Ui.Ink,false,order)
            order+=1
        end
        local objectives=detail.objectives or {}
        if #objectives>0 then
            if #objectives>1 then
                paragraph(parent,"ObjectivesLabel",Copy.Get("objectives"),15,Ui.Accent,true,order)
                order+=1
            end
            for i, step in ipairs(objectives) do
                local active=step.status=="active"
                local text=objectiveLine(step,i,#objectives)
                paragraph(parent,"Objective_"..i,text,14,if active then Ui.BrightGold else Ui.Muted,active,order)
                order+=1
            end
        end
        local terminal=objectives[#objectives]
        local merged=terminal and terminal.type=="talk" and terminal.endsQuest
        local turnIn=if detail.status=="ready" and not merged then Copy.Npc(detail.turnInNpc) else nil
        if turnIn then
            paragraph(parent,"TurnIn",Copy.Get("turnIn",turnIn),14,Ui.Ink,detail.status=="ready",order)
            order+=1
        end
        local costs=detail.finishExchange and detail.finishExchange.take or {}
        if detail.status~="completed" and #costs>0 then
            paragraph(parent,"CostHeading",Copy.Get("costs"),14,Ui.Muted,true,order)
            order=itemRows(parent,"Cost",costs,order)+1
        end
        local rewards=detail.rewards or {}
        if #rewards>0 then
            paragraph(parent,"RewardHeading",Copy.Get("rewards"),15,Ui.Accent,true,order)
            order=itemRows(parent,"Reward",rewards,order)+1
        end

    end

    local tip=Ui.text(card,"",13,Ui.Ink,true)
    tip.Name="TrackingTooltip"
    tip.AnchorPoint=Vector2.new(1,0)
    tip.Size=UDim2.fromOffset(137,28)
    tip.BackgroundColor3=Ui.Background
    tip.BackgroundTransparency=.04
    tip.TextXAlignment=Enum.TextXAlignment.Center
    tip.Active,tip.Interactable,tip.Selectable=false,false,false
    tip.ZIndex=10
    tip.Visible=false
    corner(tip,6)
    Ui.border(tip)
    local anchored, source, copy
    local function relayoutTip()
        local eye=anchored
        if not eye or not eye.Parent then tip.Visible=false;return end
        local p,size=eye.AbsolutePosition,eye.AbsoluteSize
        local viewport,window=scroll.AbsolutePosition,scroll.AbsoluteSize
        if p.Y+size.Y<=viewport.Y or p.Y>=viewport.Y+window.Y then tip.Visible=false;return end
        local origin=card.AbsolutePosition
        local x=math.clamp(p.X+size.X-origin.X,137,math.max(137,card.AbsoluteSize.X-5))
        local y=p.Y+size.Y-origin.Y+2
        if y+28>card.AbsoluteSize.Y-5 then y=p.Y-origin.Y-30 end
        tip.Position=UDim2.fromOffset(x,math.max(0,y))
        tip.Text=Copy.Get(copy)
        tip.Visible=true
    end
    local function showTip(eye,reason,key)
        anchored,source,copy=eye,reason,key
        relayoutTip()
    end
    local function hideTip(eye,reason)
        if eye~=nil and (anchored~=eye or source~=reason) then return end
        anchored,source,copy=nil,nil,nil
        tip.Visible=false
    end
    scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(relayoutTip)
    card:GetPropertyChangedSignal("AbsolutePosition"):Connect(relayoutTip)
    card:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayoutTip)
    local latest={}
    local function redraw()
        local model=latest
        local scrollPoint=scroll.CanvasPosition
        hideTip(nil,nil)
        entries:ClearAllChildren()
        list(entries,7)
        heading.Text=Copy.Get("heading")
        local snapshot=model.snapshot
        if not snapshot or snapshot.ready~=true then
            paragraph(entries,"JournalStatus",Copy.Get(model.notice or (if snapshot then "unavailable" else "loading")),15,Ui.Muted,false)
            if model.notice=="connection" then button(entries,"Retry",Copy.Get("retry"),1).Activated:Connect(actions.Retry) end
        elseif #snapshot.quests==0 then
            paragraph(entries,"JournalStatus",Copy.Get("empty"),15,Ui.Muted,false)
        else
            local complete=0
            if model.notice=="connection" then
                paragraph(entries,"JournalStatus",Copy.Get("connection"),13,Ui.Muted,false,-2)
                button(entries,"Retry",Copy.Get("retry"),-1).Activated:Connect(actions.Retry)
            end
            if model.trackNotice then
                paragraph(entries,"TrackStatus",Copy.Get(model.trackNotice),13,Ui.Muted,false,0)
            end
            for index, row in ipairs(snapshot.quests) do
                local rowCard=auto(Ui.frame(entries,"Quest_"..row.id,Ui.Surface))
                rowCard.LayoutOrder=index
                corner(rowCard,7)
                list(rowCard,0)
                local unfolded=row.id==model.expanded
                local tracked=snapshot.trackedQuestId==row.id
                local clickable=row.status~="completed"
                local mobile=InputMode.IsTouchLayout()
                local eyeWanted=if clickable then Controls.FramePx("QuestTracking",mobile) else 0
                local eyeEdge=if eyeWanted>0 then math.min(64,eyeWanted) else 44
                local headingHeight=if clickable then math.max(48,eyeEdge+4) else 38
                local top=auto(Ui.frame(rowCard,"QuestRowHeading",if unfolded then Ui.Selected else Ui.Raised),headingHeight)
                top.LayoutOrder=0
                corner(top,6)
                local title=button(top,"QuestTitle","",0)
                title.BackgroundTransparency=1
                title.Size=UDim2.new(1,if clickable then -eyeEdge-5 else 0,0,headingHeight)
                if clickable then
                    local eye=Ui.button(top,"TrackingEye","")
                    eye.AnchorPoint=Vector2.new(1,0)
                    eye.Position=Controls.Position("QuestTracking",UDim2.new(1,-3,0,2),mobile)
                    eye.Size=UDim2.fromOffset(eyeEdge,eyeEdge)
                    eye.BackgroundTransparency=1
                    local key=if tracked then "untrack" else "track"
                    Controls.Apply(eye,"QuestTracking",{
                        artState=if tracked then "QuestEyeOpen" else "QuestEyeClosed",
                        color=if tracked then Ui.BrightGold else Ui.Muted,
                        frame=false,iconScale=.60,keepIconPct=true,touchOnly=mobile,
                    })
                    -- Text remains the localized action name even though the glyph is visible.
                    eye.Text=Copy.Get(key)
                    eye:SetAttribute("QuestTrackingOpen",tracked)
                    eye.Interactable=not model.pendingTrack
                    eye.Selectable=eye.Interactable
                    eye.MouseEnter:Connect(function() showTip(eye,"hover",key) end)
                    eye.MouseLeave:Connect(function() hideTip(eye,"hover") end)
                    eye.SelectionGained:Connect(function() showTip(eye,"selection",key) end)
                    eye.SelectionLost:Connect(function() hideTip(eye,"selection") end)
                    if eye.Interactable then
                        local touch,touchOrigin
                        eye.InputBegan:Connect(function(input)
                            if input.UserInputType~=Enum.UserInputType.Touch then return end
                            touch,touchOrigin=input,input.Position
                            showTip(eye,"touch",key)
                        end)
                        eye.InputEnded:Connect(function(input)
                            if input==touch then hideTip(eye,"touch") end
                        end)
                        eye.Activated:Connect(function(input)
                            if input and input==touch and touchOrigin then
                                local dx,dy=input.Position.X-touchOrigin.X,input.Position.Y-touchOrigin.Y
                                hideTip(eye,"touch")
                                if dx*dx+dy*dy>=64 then return end -- A scroll swipe is not an eye tap.
                            end
                            actions.ChangeTracking(row.id,tracked)
                        end)
                    end
                end
                padding(title,11,8)
                list(title,3)
                paragraph(title,"Name",(if unfolded then "▾  " else "▸  ")..Copy.Title(row),16,Ui.Ink,true)
                local status=Copy.Get(row.status)
                paragraph(title,"Progress",status,13,if row.status=="ready" then Ui.BrightGold else Ui.Muted,false,1)
                local nearest=if row.currentObjective then Copy.Goal(row.currentObjective)
                    elseif row.status=="ready" and row.turnInNpc then Copy.Get("turnIn",Copy.Npc(row.turnInNpc))
                    else nil
                if nearest and nearest~="" and (not unfolded or not model.detail) then
                    paragraph(title,"CurrentObjective",nearest,14,Ui.Ink,false,2)
                end
                title.Activated:Connect(function() actions.Toggle(row.id) end)
                if row.status=="completed" then complete+=1 end
                if unfolded then
                    local body=auto(Ui.frame(rowCard,"Detail"))
                    body.LayoutOrder=1
                    padding(body,11,9)
                    list(body,6)
                    local detail=model.detail
                    if detail and detail.id==row.id then
                        drawDetails(body,detail)
                    else
                        local failed=model.notice=="detailFailed"
                        paragraph(body,"DetailStatus",Copy.Get(if failed then "detailFailed" else "detailLoading"),14,Ui.Muted,false)
                        if failed then button(body,"RetryDetail",Copy.Get("retry"),1).Activated:Connect(actions.RetryDetail) end
                    end
                end
            end
            if type(snapshot.completedTotal)=="number" and snapshot.completedTotal>complete then
                paragraph(entries,"HistoryNote",Copy.Get("history",complete,snapshot.completedTotal),13,Ui.Muted,false,#snapshot.quests+1)
            end
        end
        scroll.CanvasPosition=scrollPoint
    end
    local locale=Language.Changed:Connect(redraw)
    gui.Destroying:Once(function() layoutWatch:Disconnect();locale:Disconnect() end)
    return {Gui=gui,Draw=function(model) latest=model;redraw() end}
end

return table.freeze(Window)
