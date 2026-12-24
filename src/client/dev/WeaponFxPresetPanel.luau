-- Named preset authoring over the existing Studio request/receipt bridge.
-- Local compiled catalog remains readable if the plugin/Control Center is unavailable.
local RS=game:GetService("ReplicatedStorage")
local HttpService=game:GetService("HttpService")
local Panel={}
local function make(parent,kind,p)
    local x=Instance.new(kind)
    for k,v in pairs(p)do x[k]=v end
    x.Parent=parent;return x
end
local function button(parent,name,text,x,y,w)
    local b=make(parent,"TextButton",{Name=name,Text=text,Position=UDim2.fromOffset(x,y),Size=UDim2.fromOffset(w,24),
        BackgroundColor3=Color3.fromRGB(44,55,68),BorderSizePixel=0,TextColor3=Color3.fromRGB(235,240,244),
        Font=Enum.Font.GothamBold,TextSize=11})
    make(b,"UICorner",{CornerRadius=UDim.new(0,4)})
    return b
end
function Panel.Create(parent,getSettings,onLoad,initialCatalog,initialState)
    local catalog=initialCatalog or require(RS:WaitForChild("Game1Shared"):WaitForChild("weapon"):WaitForChild("EnchantPresetData"))
    local selected=if initialState then initialState.index or 1 else 1
    local ALL="*"
    local categoryId=if initialState and type(initialState.categoryId)=="string" then initialState.categoryId else ALL
    local categories,rows={},{}
    local function rebuild(previousId)
        categories={{id=ALL,name="All"},{id="",name="Uncategorized"}}
        for _,category in ipairs(catalog.categories or {})do table.insert(categories,category) end
        local found=false
        for _,category in ipairs(categories)do if category.id==categoryId then found=true;break end end
        if not found then categoryId="" end
        rows={}
        for _,preset in ipairs(catalog.presets)do
            if categoryId==ALL or (preset.categoryId or "")==categoryId then table.insert(rows,preset) end
        end
        if previousId then
            selected=0
            for index,preset in ipairs(rows)do if preset.id==previousId then selected=index;break end end
        else selected=math.clamp(selected,1,math.max(1,#rows)) end
    end
    rebuild(nil)
    local expanded=initialState~=nil and initialState.expanded==true
    local closed=false
    local pending
    local link
    local toggle=button(parent,"PresetToggle","Presets",0,0,267)
    local body=make(parent,"Frame",{Name="PresetBody",Position=UDim2.fromOffset(0,27),Size=UDim2.fromOffset(267,139),
        BackgroundTransparency=1,Visible=false})
    local categoryBack=button(body,"PresetCategoryPrevious","<",0,0,25)
    local categoryForward=button(body,"PresetCategoryNext",">",242,0,25)
    local categoryChoice=make(body,"TextLabel",{Name="PresetCategory",Text="",Position=UDim2.fromOffset(28,0),Size=UDim2.fromOffset(211,24),
        TextColor3=Color3.fromRGB(193,211,235),TextTruncate=Enum.TextTruncate.AtEnd,BackgroundTransparency=1,Font=Enum.Font.GothamBold,TextSize=12})
    local back=button(body,"PresetPrevious","<",0,28,25)
    local forward=button(body,"PresetNext",">",242,28,25)
    local choice=make(body,"TextLabel",{Name="PresetChoice",Text="",Position=UDim2.fromOffset(28,28),Size=UDim2.fromOffset(211,24),
        TextColor3=Color3.fromRGB(239,217,164),TextTruncate=Enum.TextTruncate.AtEnd,BackgroundTransparency=1,Font=Enum.Font.GothamBold,TextSize=12})
    local name=make(body,"TextBox",{Name="PresetName",PlaceholderText="Preset name",Text="",Position=UDim2.fromOffset(0,56),
        Size=UDim2.fromOffset(267,24),BackgroundColor3=Color3.fromRGB(44,55,68),BorderSizePixel=0,
        TextColor3=Color3.fromRGB(235,240,244),Font=Enum.Font.Gotham,TextSize=12,ClearTextOnFocus=false})
    make(name,"UICorner",{CornerRadius=UDim.new(0,4)})
    local save=button(body,"PresetSaveNew","Save new",0,84,86)
    local update=button(body,"PresetUpdate","Update",90,84,87)
    local refresh=button(body,"PresetRefresh","Refresh",181,84,86)
    local status=make(body,"TextLabel",{Name="PresetStatus",Text="",TextWrapped=true,TextSize=11,
        Position=UDim2.fromOffset(0,110),Size=UDim2.fromOffset(267,27),BackgroundTransparency=1,
        TextColor3=Color3.fromRGB(196,207,215),Font=Enum.Font.Gotham,TextXAlignment=Enum.TextXAlignment.Left})
    local function row()return rows[selected] end
    local function display(resetName)
        local count=#rows
        local categoryName="All"
        for _,category in ipairs(categories)do if category.id==categoryId then categoryName=category.name;break end end
        categoryChoice.Text=string.format("%s (%d)",categoryName,count)
        local r=row()
        choice.Text=if r then string.format("%d/%d · %s",selected,count,r.name) else if count>0 then "Choose a preset" else "No saved presets"
        toggle.Text="Presets ("..#catalog.presets..") "..(if expanded then "▴" else "▾")
        if resetName then name.Text=if r then r.name else "" end
        local ready=pending==nil
        update.Active=r~=nil and ready;update.Interactable=update.Active
        save.Active=ready;save.Interactable=ready;refresh.Active=ready;refresh.Interactable=ready
        back.Active=ready and count>0;back.Interactable=back.Active;forward.Active=back.Active;forward.Interactable=forward.Active
        categoryBack.Active=ready;categoryBack.Interactable=ready;categoryForward.Active=ready;categoryForward.Interactable=ready
        name.TextEditable=ready
    end
    local function receipt(result)
        if closed or not pending or type(result)~="table" then return end
        -- A fast response can arrive before InvokeServer returns its nonce.
        if not pending.nonce then pending.early=result;return end
        if result.nonce~=pending.nonce then return end
        local previousId=row() and row().id
        local request=pending;pending=nil
        local decoded,data=pcall(HttpService.JSONDecode,HttpService,tostring(result.error))
        if result.ok and decoded and type(data)=="table" and type(data.catalog)=="table" and type(data.catalog.presets)=="table" then
            catalog=data.catalog
            local id=data.savedId or previousId
            rebuild(id)
            if id and not row() then
                -- If a selected preset was moved in the web editor, keep its
                -- identity instead of silently pointing Update at another one.
                for _,item in ipairs(catalog.presets)do
                    if item.id==id then categoryId=item.categoryId or "";rebuild(id);break end
                end
            end
            status.Text=if request.action=="save" then "Saved to Mechanics / Upgrade" else "Catalog synchronized"
            display(request.action=="save" or not row())
        else
            local detail=if decoded and type(data)=="table" and data.error then tostring(data.error) else tostring(result.error or "")
            status.Text=if detail~="" then detail:sub(1,180) else "Invalid server response; Refresh"
            display(false)
        end
    end
    local function request(action,id)
        if pending or closed then return end
        local remotes=RS:FindFirstChild("Game1Remotes")
        local remote=remotes and remotes:FindFirstChild("EnchantPresetRequest")
        local receiptEvent=remotes and remotes:FindFirstChild("EnchantPresetReceipt")
        if not remote or not receiptEvent or not receiptEvent:IsA("RemoteEvent") then status.Text="Restart Play for the preset bridge";return end
        if not link then link=receiptEvent.OnClientEvent:Connect(receipt) end
        local payload={action=action}
        if action=="save" then
            local title=name.Text:match("^%s*(.-)%s*$")
            if #title==0 then status.Text="Enter a preset name";return end
            payload.name=title;payload.id=id;payload.settings=getSettings();payload.expectedRevision=catalog.revision
            payload.categoryId=if id and row() then row().categoryId or "" elseif categoryId==ALL then "" else categoryId
        end
        local operation={action=action}
        pending=operation;status.Text="Contacting Control Center…";display(false)
        task.spawn(function()
            local ok,result=pcall(remote.InvokeServer,remote,payload)
            if closed or pending~=operation then return end
            if not ok or type(result)~="table" or not result.ok then
                pending=nil;status.Text=if ok and result and result.error then tostring(result.error) else "Bridge request failed"
                display(false);return
            end
            operation.nonce=result.nonce
            if operation.early then receipt(operation.early) end
            task.delay(12,function()
                if not closed and pending==operation then
                    pending=nil;status.Text="No server receipt. Refresh before retrying.";display(false)
                end
            end)
        end)
    end
    toggle.Activated:Connect(function()
        expanded=not expanded;body.Visible=expanded;parent.Size=UDim2.new(1,-4,0,if expanded then 168 else 25)
        display(false)
        if expanded then request("list") end
    end)
    local function stepPreset(delta)
        if closed or pending or #rows==0 then return end
        selected=if selected==0 then (if delta<0 then #rows else 1) else (selected-1+delta)%#rows+1
        display(true)
        local r=row()
        -- Arrow navigation previews immediately; no write, no extra Load step.
        onLoad(r.settings)
        status.Text="Loaded "..r.name
    end
    local function stepCategory(delta)
        if closed or pending then return end
        local index=1
        for i,category in ipairs(categories)do if category.id==categoryId then index=i;break end end
        categoryId=categories[(index-1+delta)%#categories+1].id
        selected=1;rebuild(nil);display(true)
        local r=row()
        if r then onLoad(r.settings);status.Text="Loaded "..r.name else status.Text="Category is empty; Save new to add a preset" end
    end
    categoryBack.Activated:Connect(function()stepCategory(-1)end)
    categoryForward.Activated:Connect(function()stepCategory(1)end)
    back.Activated:Connect(function()stepPreset(-1)end)
    forward.Activated:Connect(function()stepPreset(1)end)
    save.Activated:Connect(function()request("save")end)
    update.Activated:Connect(function()local r=row();if r then request("save",r.id)end end)
    refresh.Activated:Connect(function()request("list")end)
    parent.Destroying:Once(function()closed=true;pending=nil;if link then link:Disconnect()end end)
    body.Visible=expanded;parent.Size=UDim2.new(1,-4,0,if expanded then 168 else 25)
    display(true)
    if initialState and type(initialState.name)=="string" then name.Text=initialState.name end
    return {Refresh=function()request("list")end}
end
return table.freeze(Panel)
