local SystemFolders = require(script.Parent.WorkspaceSystemFolders)
-- Native Edit Mode Parts only; persistence through the authenticated agent.
local Frames = require(script.Parent:WaitForChild("SocketVolumeFrames"))
local Plot = require(script.Parent:WaitForChild("PlotVolumeContract"))
local Geometry = require(script.Parent:WaitForChild("SocketVolumeGeometry"))
local PlantSockets = require(script.Parent.StudioHousePlantSockets)
local COLORS={activation=Color3.fromRGB(50,200,125),use=Color3.fromRGB(65,150,245),aim=Color3.fromRGB(245,190,60)}
local function fixedHouseHinge(key)
    return key == "door_01_hinge_socket" or (key:match("^window_%d%d_shutter_0[12]_socket$") ~= nil and key:sub(8,9) ~= "00")
end

local function keys(map)
    local list={}
    for key in pairs(map or {}) do list[#list+1]=key end
    table.sort(list)
    return list
end
return function(services)
    local plugin,toolbar=services.plugin,services.toolbar
    local Selection,Workspace,RunService=services.Selection,services.Workspace,services.RunService
    local Http=services.HttpService
    local button=toolbar:CreateButton("Sockets","Edit registered socket volumes","", "Sockets")
    local widget=plugin:CreateDockWidgetPluginGui("Game1SocketVolumes",DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right,false,false,390,690,320,400))
    widget.Title="Sockets · Edit Mode"
    local host=Instance.new("ScrollingFrame")
    host.Size=UDim2.fromScale(1,1);host.AutomaticCanvasSize=Enum.AutomaticSize.Y;host.CanvasSize=UDim2.new();host.ScrollBarThickness=6
    host.BackgroundColor3=Color3.fromRGB(33,37,44);host.Parent=widget
    local layout=Instance.new("UIListLayout");layout.Padding=UDim.new(0,8);layout.SortOrder=Enum.SortOrder.LayoutOrder;layout.Parent=host
    local pad=Instance.new("UIPadding");pad.PaddingLeft=UDim.new(0,12);pad.PaddingRight=UDim.new(0,12);pad.PaddingTop=UDim.new(0,12);pad.PaddingBottom=UDim.new(0,12);pad.Parent=host
    local palette={panel=Color3.fromRGB(41,47,56),button=Color3.fromRGB(64,75,89),primary=Color3.fromRGB(37,119,104),muted=Color3.fromRGB(176,190,205),white=Color3.fromRGB(244,247,250),error=Color3.fromRGB(255,164,148)}
    local function round(item)
        local corner=Instance.new("UICorner");corner.CornerRadius=UDim.new(0,6);corner.Parent=item
    end
    local function text(value,kind,height,parent)
        local item=Instance.new(kind or "TextLabel")
        local container=parent or host
        item.Size=UDim2.new(1,0,0,height or 36);item.Text=value;item.TextSize=15;item.Font=Enum.Font.Gotham
        item.TextColor3=palette.white;item.BackgroundColor3=palette.button
        item.TextWrapped=true;item.LayoutOrder=#container:GetChildren();item.Parent=container
        if item:IsA("TextLabel") then item.BackgroundTransparency=1;item.TextXAlignment=Enum.TextXAlignment.Left;item.AutomaticSize=Enum.AutomaticSize.Y
        else round(item) end
        return item
    end
    local status=text("Select a placed asset in Explorer, then open Sockets.",nil,34)
    status.TextColor3=palette.muted;status.LayoutOrder=-10
    local function show(message,isError)
        local value=tostring(message)
        if isError then value=value:match("^.-:%d+: (.+)$") or value end
        status.Text=value;status.TextColor3=if isError then palette.error else palette.muted
    end
    local function http(method,payload)
        local response=Http:RequestAsync({Url=services.agentBaseUrl.."/api/socket-volumes",Method=method,
            Headers={["X-Control-Token"]=services.agentToken,["Content-Type"]="application/json"},
            Body=if payload then Http:JSONEncode(payload) else nil})
        local data=Http:JSONDecode(response.Body)
        assert(response.Success,data.error or response.Body)
        return data
    end
    local data,model,domain,slug,record,draft,folder=nil,nil,nil,nil,nil,nil,nil
    local assetInfo=nil
    local dynamic={}
    local busy=false
    local confirmRemove=nil
    local pending=nil
    local function cleanup()
        if folder then folder:Destroy();folder=nil end
        draft=nil
    end
    local function safe(fn)
        return function()
            if RunService:IsRunning() then show("Stop Play. Sockets are authored in Edit Mode only.");return end
            if busy then return end
            busy=true
            local ok,err=pcall(fn)
            busy=false
            if not ok then show(err,true) end
        end
    end
    local function action(label,fn,parent,primary)
        local item=text(label,"TextButton",36,parent)
        if primary then item.BackgroundColor3=palette.primary end
        item.Activated:Connect(safe(fn))
        return item
    end
    local render
    local function selectedModel()
        assert(not draft and not pending,"Register or cancel the current edit first")
        local selected=Selection:Get()[1]
        local found=selected and Frames.Owner(selected)
        assert(found and found:IsDescendantOf(Workspace),"Select a registered Real Estate or Location model")
        local d,s=Frames.Identity(found)
        local loaded=http("GET")
        assert(loaded.plotGroup==Plot.Group,"Socket activation contract mismatch; update Control Center")
        local known=nil
        for _, row in ipairs(loaded.assets[d] or {}) do if row.slug==s then known=row;break end end
        assert(known,"Selected model is not in the registered asset catalog")
        data,model,domain,slug=loaded,found,d,s
        assetInfo=known
        record=data.records[domain][slug] or {groups={},sockets={}}
        confirmRemove=nil
        show("Select a volume or socket below. Geometry is saved for the asset type.")
        render()
    end
    local function groupLabel(id)
        if id==Plot.Group then return "Plot · existing world volume" end
        return id and ("Local · "..id) or "—"
    end
    local function socketGroups()
        local groups=keys(record.groups)
        local plotFolder=Plot.OwnerFolder(model,Workspace,domain)
        if Plot.Volume(plotFolder,Workspace) then table.insert(groups,1,Plot.Group) end
        return groups
    end
    local function preferredAnchor(key)
        if key=="windmill_door_handle_socket" then return "windmill_door_socket" end
        return key
    end
    local function assertModel()
        assert(model and model:IsDescendantOf(Workspace),"Select an existing registered model")
        local d,s=Frames.Identity(model)
        assert(d==domain and s==slug,"Selected asset identity changed; reload")
    end
    local function setAnchor(name)
        assertModel()
        if domain=="real_estate" then
            assert(name~="door_01_handle_inside_socket" and name~="door_01_handle_outside_socket",
                "Door handle anchors are retired; use hinge")
            assert(not PlantSockets.NewName(name),"Migrate plant socket names before using this anchor")
        end
        local active=draft or pending
        if domain=="real_estate" and active and active.kind=="socket" and fixedHouseHinge(active.key) then
            assert(name==active.key,"Door USE/AIM must use its hinge")
        end
        local chosen=Frames.Anchors(model)[name]
        assert(chosen,"Missing or ambiguous anchor: "..name)
        if draft then
            assert(draft.kind=="activation" or chosen:IsA("Attachment"),"USE / AIM require a real Bone or Attachment")
            assert(Frames.AnchorFrame(chosen,draft.stable),"Anchor unavailable")
            -- Keep the world geometry the user already adjusted; Register
            -- serializes it in the newly selected anchor's local coordinates.
            draft.anchor=name
        elseif pending then
            assert(pending.kind=="activation" or chosen:IsA("Attachment"),"USE / AIM require a real Bone or Attachment")
            pending.anchor=name
        end
        show("Anchor: "..name);render()
    end
    local function chooseAnchor()
        assertModel()
        local selected=Selection:Get()[1]
        assert(selected and selected:IsA("Attachment") and selected:IsDescendantOf(model),"Select one Bone or Attachment in the asset")
        assert(Frames.Anchors(model)[selected.Name]==selected,"Anchor name must be unique within asset")
        setAnchor(selected.Name)
    end
    local function authoringFolder()
        local root=SystemFolders.Ensure(Workspace, "Game1Authoring")
        assert(root:IsA("Folder"),"Game1Authoring must be a Folder")
        local old=root:FindFirstChild("SocketVolumeDraft")
        if old then old:Destroy() end
        folder=Instance.new("Folder");folder.Name="SocketVolumeDraft";folder.Archivable=false;folder.Parent=root
    end
    local function createPart(kind,frame,size)
        local part=Instance.new("Part");part.Name=kind:upper().." Volume";part.Anchored=true
        part.CanCollide=false;part.CanTouch=false;part.CanQuery=false;part.CastShadow=false
        part.Archivable=false;part.Transparency=.72;part.Color=COLORS[kind];part.Material=Enum.Material.SmoothPlastic
        part.Size=size;part.CFrame=frame;part.Parent=folder
        return part
    end
    local function edit(kind,key,groupId,chosenAnchor)
        assertModel();assert(not draft,"Register or cancel current draft first")
        local existing=if kind=="activation" then record.groups[key] else record.sockets[key]
        local anchors=Frames.Anchors(model)
        local chosen=chosenAnchor or (existing and existing.anchor) or (kind=="activation" and Frames.RootAnchor or preferredAnchor(key))
        if kind=="socket" then
            assert(anchors[key],"Missing or ambiguous mechanics attachment: "..key)
            assert(chosen~=Frames.RootAnchor,"USE / AIM require a real Bone or Attachment")
            groupId=existing and existing.group or groupId
            assert(groupId and (groupId==Plot.Group or record.groups[groupId]),"Choose existing Plot or a registered local Activation Volume")
        end
        assert(chosen,"Choose an anchor first")
        local binding=anchors[chosen]
        assert(binding,"Missing or ambiguous anchor: "..chosen)
        local isStable=kind=="socket" and Frames.Stable(key)
        local base=Frames.AnchorFrame(binding,isStable)
        assert(base,"Anchor unavailable")
        authoringFolder()
        confirmRemove=nil
        draft={kind=kind,key=key,group=groupId,anchor=chosen,stable=isStable,parts={}}
        local function part(role,volume,size)
            local cf,sz=base,size*model:GetScale()
            if volume then cf,sz=Geometry.Frame(base,volume,model:GetScale()) end
            draft.parts[role]=createPart(role,cf,sz)
        end
        if kind=="activation" then part("activation",existing and existing.volume,Vector3.new(8,6,8))
        else
            part("use",existing and existing.use,Vector3.new(4,4,4))
            part("aim",existing and existing.aim,Vector3.new(2,3,.3))
        end
        pending=nil
        Selection:Set({draft.parts.activation or draft.parts.use})
        show("Draft · Move / Rotate / Scale native Parts, then Register. Defaults are not active until saved.")
        render()
    end
    local function save(candidate)
        local saved=http("POST",{domain=domain,slug=slug,revision=data.revision,record=candidate})
        data.revision=saved.revision;data.records=saved.records;record=data.records[domain][slug]
    end
    local function copyRecord()
        return {groups=table.clone(record.groups),sockets=table.clone(record.sockets)}
    end
    local function register()
        assertModel();assert(draft,"No draft")
        local binding=Frames.Anchors(model)[draft.anchor]
        assert(binding,"Anchor missing or ambiguous")
        local base=Frames.AnchorFrame(binding,draft.stable)
        assert(base,"Anchor unavailable")
        if draft.kind=="socket" then
            assert(binding:IsA("Attachment"),"USE / AIM require a real Bone or Attachment")
            local anchors=Frames.Anchors(model)
            assert(anchors[draft.key],"Mechanics attachment missing or ambiguous")
            local group=record.groups[draft.group]
            assert(draft.group==Plot.Group or (group and anchors[group.anchor]),"Activation anchor missing or ambiguous")
            if draft.group==Plot.Group then assert(Plot.Volume(Plot.OwnerFolder(model,Workspace,domain),Workspace),"Existing Plot Volume unavailable") end
        end
        local scale=model:GetScale()
        local function read(role)
            local part=draft.parts[role]
            assert(part and part.Parent==folder,"Missing editor Part: "..role)
            local f={base:ToObjectSpace(part.CFrame):GetComponents()}
            for i=1,3 do f[i]/=scale end
            local size=part.Size/scale
            return {frame=f,size={size.X,size.Y,size.Z}}
        end
        local candidate=copyRecord()
        if draft.kind=="activation" then candidate.groups[draft.key]={anchor=draft.anchor,volume=read("activation")}
        else
            local previous = record.sockets[draft.key]
            candidate.sockets[draft.key]={anchor=draft.anchor,group=draft.group,use=read("use"),aim=read("aim"),
                motion=previous and previous.motion}
        end
        save(candidate);cleanup();Selection:Set({model});show("Registered · sync Rojo before Play / rebuild DEV");render()
    end
    local function remove(kind,key)
        assert(not draft or (draft.kind==kind and draft.key==key),"Cancel or register draft first")
        local token=kind..":"..key
        if confirmRemove~=token then confirmRemove=token;show("Confirm removal of "..key.." by pressing Remove again");return end
        confirmRemove=nil
        local candidate=copyRecord()
        if kind=="activation" then
            for _, socket in pairs(candidate.sockets) do assert(socket.group~=key,"Remove dependent sockets first") end
            candidate.groups[key]=nil
        else candidate.sockets[key]=nil end
        save(candidate);cleanup();Selection:Set({model});show("Removed "..key);render()
    end
    local function section(title)
        local frame=Instance.new("Frame");frame.BackgroundColor3=palette.panel
        frame.Size=UDim2.new(1,0,0,0);frame.AutomaticSize=Enum.AutomaticSize.Y;frame.LayoutOrder=#host:GetChildren();frame.Parent=host;round(frame)
        local list=Instance.new("UIListLayout");list.Padding=UDim.new(0,6);list.SortOrder=Enum.SortOrder.LayoutOrder;list.Parent=frame
        local padding=Instance.new("UIPadding");padding.PaddingTop=UDim.new(0,10);padding.PaddingBottom=UDim.new(0,10);padding.PaddingLeft=UDim.new(0,10);padding.PaddingRight=UDim.new(0,10);padding.Parent=frame
        dynamic[#dynamic+1]=frame
        local heading=text(title,nil,25,frame);heading.Font=Enum.Font.GothamBold;heading.TextSize=16
        return frame
    end
    local function label(parent,value,color)
        local item=text(value,nil,22,parent);item.TextColor3=color or palette.muted;item.TextSize=14
        return item
    end
    local function row(parent,name,description,buttonText,fn,enabled)
        local frame=Instance.new("Frame");frame.Size=UDim2.new(1,0,0,52);frame.BackgroundTransparency=1;frame.LayoutOrder=#parent:GetChildren();frame.Parent=parent
        local title=text(name,nil,22,frame);title.Size=UDim2.new(1,-92,0,22);title.TextSize=15;title.Font=Enum.Font.GothamMedium;title.AutomaticSize=Enum.AutomaticSize.None;title.TextTruncate=Enum.TextTruncate.AtEnd;title.TextWrapped=false
        local detail=text(description,nil,25,frame);detail.Position=UDim2.fromOffset(0,23);detail.Size=UDim2.new(1,-92,0,25);detail.TextSize=13;detail.AutomaticSize=Enum.AutomaticSize.None;detail.TextTruncate=Enum.TextTruncate.AtEnd;detail.TextWrapped=false;detail.TextColor3=if enabled==false then palette.error else palette.muted
        if buttonText then
            local b=action(buttonText,if enabled==false then function() end else fn,frame,buttonText=="Install");b.Size=UDim2.fromOffset(82,34);b.Position=UDim2.new(1,-82,0,7)
            if enabled==false then b.Interactable=false;b.Active=false;b.AutoButtonColor=false;b.BackgroundColor3=palette.panel;b.TextColor3=palette.muted end
        end
    end
    local function cancel()
        cleanup();pending=nil;confirmRemove=nil
        if model and model.Parent then Selection:Set({model}) end
        show("Edit discarded.");render()
    end
    local function startSocket(key)
        local groups=socketGroups()
        local preferred=if key=="door_01_hinge_socket" or key=="windmill_door_handle_socket" then Plot.Group else "House"
        local chosen=if table.find(groups,preferred) then preferred else nil
        local preferredBone=preferredAnchor(key)
        local anchors=Frames.Anchors(model)
        if chosen and anchors[key] and anchors[preferredBone] then
            edit("socket",key,chosen,preferredBone)
            return
        end
        pending={kind="socket",key=key,anchor=preferredBone,group=chosen}
        show("Choose activation and anchor, then create USE / AIM blocks.");render()
    end
    local function groupChoices(parent,current,onChoose)
        local groups=socketGroups()
        if #groups==0 then label(parent,"No activation available. Create a local volume first.",palette.error) end
        for _, id in ipairs(groups) do
            action((if id==current then "✓  " else "     ")..groupLabel(id),function() onChoose(id);render() end,parent,id==current)
        end
    end
    render=function()
        for _, item in ipairs(dynamic) do item:Destroy() end;table.clear(dynamic)
        if not record then
            local empty=section("Choose asset")
            label(empty,"Select a registered house or location asset in Explorer.")
            action("Use selected asset / Refresh",selectedModel,empty,true)
            return
        end
        local identity=section(if domain=="real_estate" then "Real Estate" else "Location Assets")
        local name=label(identity,slug,palette.white);name.Font=Enum.Font.GothamBold;name.TextSize=17
        local plotFolder=Plot.OwnerFolder(model,Workspace,domain)
        local plotVolume=Plot.Volume(plotFolder,Workspace)
        label(identity,if plotVolume then "Plot "..plotFolder.Name.." · existing" elseif plotFolder then "Plot "..plotFolder.Name.." · unavailable" else "No plot · standalone asset")
        if not draft and not pending then action("Use selected asset / Refresh",selectedModel,identity) end
        if pending then
            local panel=section(if pending.kind=="activation" then "New activation volume" else "Install · "..data.types[domain][pending.key])
            if pending.kind=="activation" then
                local input=text(pending.key or (if domain=="real_estate" then "House" else "Custom"),"TextBox",36,panel);input.ClearTextOnFocus=false
                input.FocusLost:Connect(function() if pending and pending.kind=="activation" then pending.key=input.Text end end)
                label(panel,"Anchor · "..pending.anchor)
                action("Use selected Bone / Attachment",chooseAnchor,panel)
                action("Use asset root",function() setAnchor(Frames.RootAnchor) end,panel)
                action("Create Activation Volume",function()
                    local key=input.Text
                    assert(key:match("^[%w_-]+$") and key:lower()~="plot","Enter a unique local ID (Plot already exists)")
                    assert(not record.groups[key],"Group already exists")
                    edit("activation",key,nil,pending.anchor)
                end,panel,true)
            else
                label(panel,"Activation")
                groupChoices(panel,pending.group,function(id) pending.group=id end)
                local validAnchor=Frames.Anchors(model)[pending.anchor]
                label(panel,"Anchor · "..pending.anchor,if validAnchor then palette.muted else palette.error)
                if not fixedHouseHinge(pending.key) then action("Use selected Bone / Attachment",chooseAnchor,panel) end
                if not validAnchor then label(panel,if pending.key=="door_01_hinge_socket" then "Canonical door hinge missing or ambiguous. Check DoorAssembly and Sync." else "Required anchor missing or ambiguous. Select the correct existing bone in Explorer.",palette.error) end
                action("Create USE / AIM",function()
                    assert(pending.group and table.find(socketGroups(),pending.group),"Select available Activation Volume first")
                    edit("socket",pending.key,pending.group,pending.anchor)
                end,panel,true)
            end
            action("Cancel",cancel,panel)
            return
        end
        if draft then
            local panel=section("Edit · "..(if draft.kind=="socket" then data.types[domain][draft.key] else draft.key))
            label(panel,"Move, Rotate or Scale the selected Part in Studio.")
            for _, role in ipairs({"activation","use","aim"}) do
                local part=draft.parts[role]
                if part then
                    local pick=action("Select "..role:upper().." Volume",function() Selection:Set({part}) end,panel)
                    pick.BackgroundColor3=COLORS[role]:Lerp(palette.panel,.48)
                end
            end
            label(panel,"Anchor · "..draft.anchor)
            if not (draft.kind=="socket" and domain=="real_estate" and fixedHouseHinge(draft.key)) then action("Use selected Bone / Attachment",chooseAnchor,panel) end
            if draft.kind=="activation" then action("Use asset root",function() setAnchor(Frames.RootAnchor) end,panel) end
            if draft.kind=="socket" then
                label(panel,"Activation")
                groupChoices(panel,draft.group,function(id) draft.group=id end)
            end
            action("Register",register,panel,true)
            action("Cancel",cancel,panel)
            if (draft.kind=="activation" and record.groups[draft.key]) or (draft.kind=="socket" and record.sockets[draft.key]) then
                action("Remove",function()
                    remove(draft.kind,draft.key)
                end,panel)
            end
            return
        end
        if domain=="real_estate" then
            action("Migrate plant socket names · all copies",function()
                assertModel()
                local changes=PlantSockets.Plan(PlantSockets.AssetOwners(slug,game:GetService("ServerStorage")))
                if #changes==0 then show("Plant sockets already canonical");render();return end
                local history=game:GetService("ChangeHistoryService")
                local recording=history:TryBeginRecording("Migrate house plant socket names")
                assert(recording,"Cannot begin Studio recording; retry after current edit")
                local ok,count=pcall(PlantSockets.Apply,changes)
                history:FinishRecording(recording,if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel)
                assert(ok,count)
                show(tostring(count).." plant socket names migrated. Save Place.");render()
            end,identity)
        end
        local activation=section("Activation volumes")
        if plotVolume then
            row(activation,"Plot "..plotFolder.Name,"Existing · read-only","Select",function()
                local current=Plot.Volume(Plot.OwnerFolder(model,Workspace,domain),Workspace)
                assert(current,"Plot Volume missing or ambiguous");Selection:Set({current})
            end)
        end
        for _, id in ipairs(keys(record.groups)) do
            local group=record.groups[id]
            row(activation,id,if id:lower()=="plot" then "Local · not existing Plot" else "Local · registered","Edit",function() edit("activation",id) end)
        end
        action("+ Add Local Activation Volume",function()
            pending={kind="activation",key=if domain=="real_estate" then "House" else "Custom",anchor=Frames.RootAnchor};render()
        end,activation)
        local sockets=section("Interaction sockets")
        local anchors=Frames.Anchors(model)
        local groups=socketGroups()
        local missing={}
        local orderedKeys=keys(data.types[domain])
        table.sort(orderedKeys,function(a,b) return data.types[domain][a]<data.types[domain][b] end)
        for _, key in ipairs(orderedKeys) do
            if table.find(assetInfo.allowed,key) then
                local title=data.types[domain][key]
                local existing=record.sockets[key]
                if existing then
                    local valid=anchors[key] and anchors[existing.anchor]
                    row(sockets,title,if valid then groupLabel(existing.group).." · registered" else "Anchor unavailable · remove in AM","Edit",function() edit("socket",key) end,not not valid)
                elseif anchors[key] then
                    local valid=anchors[preferredAnchor(key)]~=nil and anchors[preferredAnchor(key)]~=false
                    row(sockets,title,if #groups==0 then "Create activation first" elseif valid then "Not installed" else "Choose anchor","Install",function() startSocket(key) end,#groups>0)
                else
                    if table.find(assetInfo.expected,key) or anchors[key]==false then table.insert(missing,title.." · "..(if anchors[key]==false then "ambiguous attachment" else "attachment missing")) end
                end
            end
        end
        if #missing>0 then
            local problems=section("Needs attention")
            for _, message in ipairs(missing) do label(problems,message,palette.error) end
        end
    end
    render()
    button.Click:Connect(function()
        if RunService:IsRunning() then return end
        if not widget.Enabled then
            local root=SystemFolders.Find(Workspace, "Game1Authoring")
            local orphan=root and root:FindFirstChild("SocketVolumeDraft")
            if orphan then orphan:Destroy() end
        end
        widget.Enabled=not widget.Enabled
        if widget.Enabled and not draft and not pending and Selection:Get()[1] and Frames.Owner(Selection:Get()[1]) then safe(selectedModel)() end
    end)
    widget:GetPropertyChangedSignal("Enabled"):Connect(function()
        if not widget.Enabled and (draft or pending) then cleanup();pending=nil;render() end
    end)
    RunService:GetPropertyChangedSignal("RunState"):Connect(function()
        if RunService:IsRunning() then cleanup();pending=nil;widget.Enabled=false;render() end
    end)
    plugin.Unloading:Connect(cleanup)
end
