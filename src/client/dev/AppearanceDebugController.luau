-- Runtime diagnostic, client-local. Shared access and dock on PC and mobile.
local Players=game:GetService("Players")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Access=require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Dock=require(script.Parent:WaitForChild("StudioDebugDock"))
local Session=require(script.Parent:WaitForChild("AppearanceDebugSession"))
local Controller={}
local started=false
local function make(parent,class,props)
    local item=Instance.new(class)
    for key,value in pairs(props) do item[key]=value end
    item.Parent=parent
    return item
end
local function button(parent,text,width)
    local b=make(parent,"TextButton",{Text=text,Size=UDim2.new(width or 1,-4,0,38),BorderSizePixel=0,
        Font=Enum.Font.GothamMedium,TextSize=14,TextColor3=Color3.fromRGB(236,244,248),BackgroundColor3=Color3.fromRGB(40,53,65),TextWrapped=true})
    make(b,"UICorner",{CornerRadius=UDim.new(0,6)})
    return b
end
local function label(parent,text,height)
    return make(parent,"TextLabel",{Text=text,Size=UDim2.new(1,-4,0,height),BackgroundTransparency=1,
        Font=Enum.Font.Gotham,TextSize=13,TextColor3=Color3.fromRGB(218,231,240),TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left})
end
local function pair(parent)
    local row=make(parent,"Frame",{Size=UDim2.new(1,0,0,38),BackgroundTransparency=1})
    make(row,"UIListLayout",{FillDirection=Enum.FillDirection.Horizontal,Padding=UDim.new(0,4)})
    return row
end
function Controller.Start()
    if started or not Access.ClientAllowed() then return end
    started=true
    local playerGui=Players.LocalPlayer:WaitForChild("PlayerGui")
    local session=Session.new()
    local gui=make(playerGui,"ScreenGui",{Name="Game1AppearanceDebugGui",ResetOnSpawn=false})
    local launcher=button(gui,"AP")
    launcher.Size=UDim2.fromOffset(Dock.ButtonSize,Dock.ButtonSize)
    local panel=make(gui,"Frame",{Visible=false,Size=UDim2.fromOffset(350,384),BackgroundColor3=Color3.fromRGB(20,29,37),BorderSizePixel=0})
    make(panel,"UICorner",{CornerRadius=UDim.new(0,8)})
    local scroll=make(panel,"ScrollingFrame",{Position=UDim2.fromOffset(8,8),Size=UDim2.new(1,-16,1,-16),
        BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y})
    make(scroll,"UIListLayout",{Padding=UDim.new(0,5),SortOrder=Enum.SortOrder.LayoutOrder})
    local title=label(scroll,"Appearance · white Plastic / no atlases",28)
    title.Font=Enum.Font.GothamBold
    local mode=button(scroll,"Enable white mode")
    local status=label(scroll,"OFF · normal appearance",40)
    local groupLabel=label(scroll,"Group: —",38)
    local g=pair(scroll)
    local prev=button(g,"‹ Group",.5)
    local nextGroup=button(g,"Group ›",.5)
    local restoreGroup=button(scroll,"Restore this group")
    local modelLabel=label(scroll,"Model: —",48)
    local m=pair(scroll)
    local prevModel=button(m,"‹ Model",.5)
    local nextModel=button(m,"Model ›",.5)
    local restoreModel=button(scroll,"Restore this model")
    local r=pair(scroll)
    local refresh=button(r,"Refresh list",.5)
    local reset=button(r,"White all again",.5)
    for index,child in ipairs(scroll:GetChildren()) do if child:IsA("GuiObject") then child.LayoutOrder=index end end
    local groupIndex,modelIndex=1,1
    local selectedGroup,selectedModel=nil,nil
    local rows={}
    local function enabled(button,yes)
        button.Active=yes;button.AutoButtonColor=yes
        button.TextTransparency=if yes then 0 else .55
    end
    local function render(keepSelection)
        local count
        rows,count=session:Rows()
        if keepSelection and selectedGroup then
            for i,row in ipairs(rows) do if row.name==selectedGroup then groupIndex=i;break end end
        end
        groupIndex=math.clamp(groupIndex,1,math.max(1,#rows))
        local group=rows[groupIndex]
        if keepSelection and group and selectedModel then
            for i,row in ipairs(group.models) do if row.key==selectedModel then modelIndex=i;break end end
        end
        modelIndex=math.clamp(modelIndex,1,math.max(1,group and #group.models or 0))
        local model=group and group.models[modelIndex]
        selectedGroup=group and group.name
        selectedModel=model and model.key
        playerGui:SetAttribute("Game1AppearanceDebugActive",session.enabled)
        mode.Text=if session.enabled then "Disable · restore everything" else "Enable white mode"
        status.Text=if session.enabled then string.format("ON · %d remaining groups · %d objects\nErrors: %d",#rows,count,session.errors) else string.format("OFF · normal appearance · errors: %d",session.errors)
        groupLabel.Text=if group then string.format("Group %d/%d · %s (%d models)",groupIndex,#rows,group.name,#group.models) else "Group: —"
        modelLabel.Text=if model then string.format("Model %d/%d · %s",modelIndex,#group.models,model.label) else "Model: —"
        for _,b in ipairs({prev,nextGroup,restoreGroup}) do enabled(b,group~=nil) end
        for _,b in ipairs({prevModel,nextModel,restoreModel}) do enabled(b,model~=nil) end
        enabled(reset,session.enabled)
        enabled(refresh,session.enabled)
    end
    mode.Activated:Connect(function()
        if session.enabled then session:Stop() else session:Start() end
        groupIndex,modelIndex=1,1;render(false)
    end)
    reset.Activated:Connect(function()
        if not session.enabled then return end
        session:Stop();session:Start();groupIndex,modelIndex=1,1;render(false)
    end)
    refresh.Activated:Connect(function() render(true) end)
    local function shiftGroup(delta)
        render(true)
        if #rows==0 then return end
        groupIndex=(groupIndex-1+delta)%#rows+1;modelIndex=1;render(false)
    end
    prev.Activated:Connect(function() shiftGroup(-1) end)
    nextGroup.Activated:Connect(function() shiftGroup(1) end)
    local function shiftModel(delta)
        render(true)
        local group=rows[groupIndex]
        if not group then return end
        modelIndex=(modelIndex-1+delta)%#group.models+1;render(false)
    end
    prevModel.Activated:Connect(function() shiftModel(-1) end)
    nextModel.Activated:Connect(function() shiftModel(1) end)
    restoreGroup.Activated:Connect(function()
        if selectedGroup then session:RestoreGroup(selectedGroup);modelIndex=1;render(false) end
    end)
    restoreModel.Activated:Connect(function()
        if selectedModel then session:RestoreModel(selectedModel);render(false) end
    end)
    local open="Game1DebugPanelOpen"
    local function syncPanel()
        panel.Visible=playerGui:GetAttribute(open)=="AP"
        if panel.Visible then render(true) end
    end
    launcher.Activated:Connect(function() playerGui:SetAttribute(open,if panel.Visible then "" else "AP") end)
    playerGui:GetAttributeChangedSignal(open):Connect(syncPanel)
    gui.Destroying:Connect(function() session:Stop();playerGui:SetAttribute("Game1AppearanceDebugActive",false) end)
    Dock.Bind("AP",launcher,panel,350,true,440)
    syncPanel()
end
return table.freeze(Controller)
