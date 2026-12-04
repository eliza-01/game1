-- M742 · Water Tuner. Authoring owns persisted profiles; preview owns only
-- non-archivable render objects. The same renderer runs on gameplay clients.
local Palette = require(script.Parent.StudioColorPalette)
local Profile = require(script.Parent.WaterProfile)
local Renderer = require(script.Parent.WaterSurfaceRenderer)
local Selection = game:GetService("Selection")
local Collection = game:GetService("CollectionService")
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local Run = game:GetService("RunService")
local Tuner = {}
local ORIGINAL = {"Color","Material","MaterialVariant","Transparency","Reflectance","CastShadow","Anchored","CanCollide","CanTouch","CanQuery"}
local function saveOriginal(part)
    if part:GetAttribute("Game1WaterOriginalMaterial") then
        -- M740/M741 did not change MaterialVariant or store it. Capture it
        -- on the first M742 save before clearing it.
        if part:GetAttribute("Game1WaterOriginalMaterialVariant")==nil then
            part:SetAttribute("Game1WaterOriginalMaterialVariant",part.MaterialVariant)
        end
        return
    end
    for _,key in ipairs(ORIGINAL) do
        local value=part[key]
        if key=="Material" then value=value.Name end
        part:SetAttribute("Game1WaterOriginal"..key,value)
    end
end
local function restoreOriginal(part)
    -- FULL is water-specific; an independent Extra Hide range survives removal.
    part:SetAttribute("Game1ExtraRangeFull",nil)
    local collision=part:GetAttribute("Game1WaterOriginalCanCollide")
    for _,key in ipairs(ORIGINAL) do
        local attr="Game1WaterOriginal"..key
        local value=part:GetAttribute(attr)
        if value~=nil then
            if key=="Material" then part.Material=Enum.Material[value]
            elseif key~="CanCollide" then part[key]=value end
            part:SetAttribute(attr,nil)
        end
    end
    if collision~=nil then part.CanCollide=collision end
end
-- Saved groups are discoverable independently of Studio Selection. Existing
-- M740 groups have no name; use their first Part name until explicitly saved.
local function savedGroups()
    local groups={}
    for _,part in ipairs(Collection:GetTagged(Profile.Tag)) do
        local id=part:GetAttribute(Profile.GroupAttribute)
        if part:IsDescendantOf(workspace) and type(id)=="string" and id~="" then
            local group=groups[id]
            if not group then
                group={id=id,parts={},raw=part:GetAttribute(Profile.DataAttribute),name=part:GetAttribute(Profile.NameAttribute),fallback=part.Name}
                groups[id]=group
            end
            if group.raw~=part:GetAttribute(Profile.DataAttribute) then group.conflict=true end
            if part.Name<group.fallback then group.fallback=part.Name end
            group.parts[#group.parts+1]=part
        end
    end
    for _,group in pairs(groups) do
        if type(group.name)~="string" or group.name=="" then group.name=group.fallback end
    end
    return groups
end
local function selectedParts(existing)
    local parts,seen={},{}
    for _,part in ipairs(existing or {}) do parts[#parts+1]=part;seen[part]=true end
    local selection=Selection:Get()
    if #selection==0 then return nil,"Select one or more water Parts in Workspace" end
    for _,part in ipairs(selection) do
        if not part:IsA("Part") then return nil,"Select block Parts, not Models or folders" end
        if not seen[part] then parts[#parts+1]=part;seen[part]=true end
    end
    local ok,reason=Profile.ValidateParts(parts)
    if not ok then return nil,reason end
    return parts
end
local function checkSurface(parts)
    return Profile.ValidateParts(parts)
end
-- Replace only visual children attached to this Part's top face. Other
-- faces, attachments, scripts, geometry and unrelated children are untouched.
local function topVisual(part,child)
    if child:IsA("Decal") then return child.Face==Enum.NormalId.Top end
    return child:IsA("SurfaceGui") and child.Face==Enum.NormalId.Top
        and (not child.Adornee or child.Adornee==part)
end
local function liveVisual(child)
    return not child.Archivable and (child.Name=="Game1WaterLiveBase" or child.Name=="Game1WaterLivePattern"
        or child.Name=="Game1WaterLiveRipples")
end
local function clearTop(part)
    for _,child in ipairs(part:GetChildren()) do
        if topVisual(part,child) then child:Destroy() end
    end
end
local function apply(parts,p,id,name,previous)
    local encoded=Http:JSONEncode(p)
    History:SetWaypoint("Before Water Tuner apply")
    local keep={}
    for _,part in ipairs(parts) do keep[part]=true end
    for _,part in ipairs(previous or {}) do
        if not keep[part] and part.Parent and part:GetAttribute(Profile.GroupAttribute)==id then
            Collection:RemoveTag(part,Profile.Tag)
            part:SetAttribute(Profile.GroupAttribute,nil)
            part:SetAttribute(Profile.DataAttribute,nil)
            part:SetAttribute(Profile.NameAttribute,nil)
            restoreOriginal(part)
        end
    end
    for _,part in ipairs(parts) do
        saveOriginal(part)
        clearTop(part)
        part.Material=Enum.Material.SmoothPlastic
        part.MaterialVariant=""
        part.Color=Profile.Color(p.waterColor)
        part.Transparency=0
        part.Reflectance=0
        part.CastShadow=false
        part.Anchored=true
        part.CanCollide=false
        part.CanTouch=false
        part.CanQuery=false
        part:SetAttribute(Profile.GroupAttribute,id)
        part:SetAttribute(Profile.DataAttribute,encoded)
        part:SetAttribute(Profile.NameAttribute,name)
        Collection:AddTag(part,Profile.Tag)
    end
    History:SetWaypoint("Water Tuner apply")
end
local function remove(parts)
    History:SetWaypoint("Before Water Tuner remove")
    for _,part in ipairs(parts) do
        if Collection:HasTag(part,Profile.Tag) then
            Collection:RemoveTag(part,Profile.Tag)
            part:SetAttribute(Profile.GroupAttribute,nil)
            part:SetAttribute(Profile.DataAttribute,nil)
            part:SetAttribute(Profile.NameAttribute,nil)
            restoreOriginal(part)
        end
    end
    History:SetWaypoint("Water Tuner remove")
end
function Tuner.new(plugin,toolbar)
    local button=toolbar:CreateButton("Game1WaterTuner","Author water groups in Studio","","Water Tuner")
    button.ClickableWhenViewportHidden=true
    local dock=plugin:CreateDockWidgetPluginGui("Game1WaterTuner_v1",DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right,false,false,380,660,300,360))
    dock.Title="game1 · Water Tuner"
    local bg=Color3.fromRGB(26,31,39)
    local panel=Color3.fromRGB(43,52,63)
    local fg=Color3.fromRGB(231,238,243)
    local accent=Color3.fromRGB(187,219,211)
    local primary=Color3.fromRGB(36,95,96)
    local root=Instance.new("Frame")
    root.Size=UDim2.fromScale(1,1);root.BackgroundColor3=bg;root.BorderSizePixel=0;root.Parent=dock
    local function stack(parent,spacing)
        local l=Instance.new("UIListLayout");l.SortOrder=Enum.SortOrder.LayoutOrder;l.Padding=UDim.new(0,spacing or 5);l.Parent=parent
    end
    local function text(parent,class,value,height)
        local obj=Instance.new(class)
        obj.Size=UDim2.new(1,0,0,height or 30);obj.BackgroundColor3=panel;obj.BorderSizePixel=0
        obj.Text=value;obj.TextColor3=fg;obj.Font=Enum.Font.SourceSans;obj.TextSize=15
        obj.LayoutOrder=#parent:GetChildren();obj.Parent=parent
        return obj
    end
    local function label(parent,value,height)
        local obj=text(parent,"TextLabel",value,height or 26)
        obj.BackgroundTransparency=1;obj.TextXAlignment=Enum.TextXAlignment.Left;obj.TextWrapped=true
        return obj
    end
    local status=label(root,"Water groups",48);status.Position=UDim2.fromOffset(9,4);status.Size=UDim2.new(1,-18,0,48);status.TextColor3=accent
    local scroll=Instance.new("ScrollingFrame");scroll.Position=UDim2.fromOffset(9,56);scroll.Size=UDim2.new(1,-18,1,-110);scroll.BackgroundTransparency=1;scroll.BorderSizePixel=0;scroll.ScrollBarThickness=6;scroll.CanvasSize=UDim2.new();scroll.AutomaticCanvasSize=Enum.AutomaticSize.Y;scroll.Parent=root
    local pad=Instance.new("UIPadding");pad.PaddingRight=UDim.new(0,9);pad.PaddingBottom=UDim.new(0,8);pad.Parent=scroll
    local content=Instance.new("Frame");content.BackgroundTransparency=1;content.Size=UDim2.new(1,0,0,0);content.AutomaticSize=Enum.AutomaticSize.Y;content.Parent=scroll;stack(content,6)
    local footer=Instance.new("Frame");footer.BackgroundTransparency=1;footer.Position=UDim2.new(0,9,1,-48);footer.Size=UDim2.new(1,-18,0,40);footer.Parent=root
    local action=text(footer,"TextButton","Preview · ON",36);action.BackgroundColor3=primary
    local target=nil
    local lastProfile=Profile.Normalize()
    local renderers={}
    -- Temporary visual suppression is reversible on discard/close. Actual
    -- deletion is only part of the explicit Save transaction (Studio Undo).
    local suppressed={}
    local previewEnabled=true
    local revision,busy,clockRunning,unloaded=0,false,false,false
    local renderList,renderEditor,requestPreview
    local backButton
    local function guard()
        if Run:IsRunning() then status.Text="Stop Play before editing water";return false end
        return true
    end
    local function click(parent,caption,callback,highlight)
        local item=text(parent,"TextButton",caption,32)
        if highlight then item.BackgroundColor3=primary end
        item.Activated:Connect(function() if guard() then callback() end end)
        return item
    end
    local function clear()
        content:ClearAllChildren();stack(content,6);scroll.CanvasPosition=Vector2.zero
    end
    local function restoreSuppressed(partSet)
        for child,state in pairs(suppressed) do
            if not partSet or partSet[state.part] then
                if child.Parent then child[state.property]=state.value end
                suppressed[child]=nil
            end
        end
    end
    local function syncSuppressed()
        local visible={}
        -- Suppress conflicts only on the group being edited, not on all
        -- other saved groups that happen to be displayed in the preview.
        local entry=target and renderers[target.id]
        if entry then for part in pairs(entry.geometry) do visible[part]=true end end
        for child,state in pairs(suppressed) do
            if not child.Parent or not visible[state.part] or child.Parent~=state.part then
                if child.Parent then child[state.property]=state.value end
                suppressed[child]=nil
            end
        end
        for part in pairs(visible) do
            for _,child in ipairs(part:GetChildren()) do
                if topVisual(part,child) and not liveVisual(child) and not suppressed[child] then
                    local property,value
                    if child:IsA("Decal") then property,value="LocalTransparencyModifier",1 else property,value="Enabled",false end
                    suppressed[child]={part=part,property=property,value=child[property]}
                    child[property]=value
                end
            end
        end
    end
    local function stopPreview()
        for id,entry in pairs(renderers) do entry.renderer:Destroy();renderers[id]=nil end
        restoreSuppressed()
    end
    local function detachViews(parts)
        local set={}
        for _,part in ipairs(parts) do set[part]=true end
        for _,entry in pairs(renderers) do
            for part in pairs(set) do
                if entry.geometry[part] then entry.renderer:Remove(part);entry.geometry[part]=nil end
            end
        end
        restoreSuppressed(set)
    end
    local function canPreview()
        return previewEnabled and dock.Enabled and not Run:IsRunning() and not unloaded
    end
    local function startClock()
        if clockRunning then return end
        clockRunning=true
        task.spawn(function()
            while next(renderers) and canPreview() do
                local now=os.clock()
                local camera=workspace.CurrentCamera
                local point=camera and camera.CFrame.Position
                for id,entry in pairs(renderers) do
                    local ok,err=pcall(entry.renderer.Step,entry.renderer,now,point)
                    if not ok then entry.renderer:Destroy();renderers[id]=nil;syncSuppressed();status.Text="Preview stopped: "..tostring(err) end
                end
                task.wait(1/30)
            end
            if not canPreview() then stopPreview() end
            clockRunning=false
        end)
    end
    local keys={}
    for _,section in ipairs(Profile.Sections) do for _,field in ipairs(section.fields) do keys[#keys+1]=field[1] end end
    local function syncViews(entry,parts)
        local keep={}
        for _,part in ipairs(parts) do
            keep[part]=true
            local old=entry.geometry[part]
            if old and (old.cf~=part.CFrame or old.size~=part.Size) then entry.renderer:Remove(part);old=nil end
            if not old then
                entry.renderer:Add(part,os.clock())
                entry.geometry[part]={cf=part.CFrame,size=part.Size}
            end
        end
        for part in pairs(entry.geometry) do
            if not keep[part] then entry.renderer:Remove(part);entry.geometry[part]=nil end
        end
    end
    requestPreview=function()
        revision+=1
        if not canPreview() then stopPreview();return end
        if busy then return end
        busy=true
        task.spawn(function()
            while canPreview() do
                local token=revision
                local groups=savedGroups()
                if target then
                    local claimed={}
                    for _,part in ipairs(target.parts) do claimed[part]=true end
                    -- A draft temporarily owns its selected Parts. Exclude
                    -- them from former saved groups in preview, but do not
                    -- mutate the stored group until Save.
                    for id,group in pairs(groups) do
                        if id~=target.id then
                            local remaining={}
                            for _,part in ipairs(group.parts) do if not claimed[part] then remaining[#remaining+1]=part end end
                            if #remaining==0 then groups[id]=nil else group.parts=remaining end
                        end
                    end
                    groups[target.id]={parts=table.clone(target.parts),profile=Profile.Normalize(target.profile),name=target.name}
                end
                -- Remove obsolete memberships before adding new views, so
                -- transferring a Part never leaves two live renderers on it.
                for id,entry in pairs(renderers) do
                    local group=groups[id]
                    if not group then entry.renderer:Destroy();renderers[id]=nil
                    else
                        local keep={};for _,part in ipairs(group.parts) do keep[part]=true end
                        for part in pairs(entry.geometry) do
                            if not keep[part] then entry.renderer:Remove(part);entry.geometry[part]=nil end
                        end
                    end
                end
                for id,group in pairs(groups) do
                    if token~=revision or not canPreview() then break end
                    local p=group.profile or Profile.Decode(Http,group.raw,group.parts[1])
                    local ok,reason=checkSurface(group.parts)
                    if not p or group.conflict or not ok then
                        local old=renderers[id];if old then old.renderer:Destroy();renderers[id]=nil end
                        status.Text=group.name..": "..tostring(reason or "Invalid saved profile")
                    else
                        local signature=Profile.Key(p,keys)
                        local entry=renderers[id]
                        if not entry or entry.signature~=signature then
                            local built,result=pcall(Renderer.new,p)
                            if token~=revision or not canPreview() then
                                if built then result:Destroy() end
                                break
                            end
                            if built then
                                if entry then entry.renderer:Destroy() end
                                entry={renderer=result,signature=signature,geometry={}}
                                renderers[id]=entry
                            else status.Text="Preview failed: "..tostring(result) end
                        end
                        if entry then
                            local updated,err=pcall(syncViews,entry,group.parts)
                            if not updated then entry.renderer:Destroy();renderers[id]=nil;status.Text="Preview failed: "..tostring(err) end
                        end
                    end
                end
                syncSuppressed()
                startClock()
                if token==revision then break end
            end
            busy=false
        end)
    end
    local function openGroup(group)
        local p,reason=Profile.Decode(Http,group.raw,group.parts[1])
        if not p or group.conflict then status.Text=reason or "Conflicting saved profiles";return end
        local ok,err=checkSurface(group.parts)
        if not ok then status.Text=err;return end
        previewEnabled=true
        target={id=group.id,name=group.name,parts=table.clone(group.parts),profile=p,saved=true,dirty=false}
        Selection:Set(group.parts)
        renderEditor();requestPreview()
    end
    renderList=function()
        target=nil;clear()
        action.Text=previewEnabled and "Preview · ON" or "Preview · OFF"
        local groups=savedGroups()
        local rows={};for _,group in pairs(groups) do rows[#rows+1]=group end
        table.sort(rows,function(a,b) if a.name==b.name then return a.id<b.id end;return a.name:lower()<b.name:lower() end)
        status.Text=#rows.." saved water group(s) · select Parts to create"
        click(content,"+  New water from selection",function()
            local parts,err=selectedParts()
            if not parts then status.Text=err;return end
            local ok,reason=checkSurface(parts);if not ok then status.Text=reason;return end
            previewEnabled=true
            target={id=Http:GenerateGUID(false),name=parts[1].Name,parts=parts,profile=Profile.Normalize(lastProfile),saved=false,dirty=true}
            renderEditor();requestPreview()
        end,true)
        click(content,"Open selected water",function()
            local selection=Selection:Get()
            local id=selection[1] and selection[1]:GetAttribute(Profile.GroupAttribute)
            local group=id and savedGroups()[id]
            if not group then status.Text="Select a saved water Part first";return end
            openGroup(group)
        end)
        click(content,"Refresh groups / geometry",function() renderList();requestPreview() end)
        local search=text(content,"TextBox","",30);search.PlaceholderText="Search water groups…";search.ClearTextOnFocus=false
        label(content,"SAVED WATER",24)
        local buttons={}
        for _,group in ipairs(rows) do
            local item=click(content,group.name.."  ·  "..#group.parts.." Parts  ›",function() openGroup(group) end)
            item.TextTruncate=Enum.TextTruncate.AtEnd
            buttons[#buttons+1]={item=item,name=group.name:lower()}
        end
        search:GetPropertyChangedSignal("Text"):Connect(function()
            local q=search.Text:lower()
            for _,row in ipairs(buttons) do row.item.Visible=string.find(row.name,q,1,true)~=nil end
        end)
        if #rows==0 then label(content,"Select a Part in the map, then create water. Save it before creating the next one.",54) end
    end
    local function markDirty()
        target.dirty=true;action.Text="Save water group *"
        if backButton then backButton.Text="‹  Discard changes / Back" end
        status.Text=#target.parts.." Parts · unsaved changes"..(target.overlap and " · overlap may flicker" or "")
    end
    renderEditor=function()
        clear()
        local current=target
        action.Text=current.dirty and "Save water group *" or "Save water group"
        current.overlap=Profile.HasOverlap(current.parts)
        status.Text=#current.parts.." Parts · "..(current.dirty and "unsaved changes" or "saved")..(current.overlap and " · overlap may flicker" or "")
        backButton=click(content,current.dirty and "‹  Discard changes / Back" or "‹  Back to water groups",function() renderList();requestPreview() end)
        label(content,"WATER GROUP",23)
        local name=text(content,"TextBox",current.name,32);name.ClearTextOnFocus=false;name.PlaceholderText="Water group name"
        name.FocusLost:Connect(function()
            if target~=current then return end
            local value=name.Text:match("^%s*(.-)%s*$")
            if #value==0 or #value>64 then name.Text=current.name;status.Text="Name must be 1–64 characters";return end
            if value~=current.name then current.name=value;markDirty() end
        end)
        local function updateMembership(parts)
            local ok,reason=checkSurface(parts)
            if not ok then status.Text=reason;return end
            current.parts=parts;current.dirty=true;renderEditor();requestPreview()
        end
        click(content,"+  Add selected Parts",function()
            local parts,err=selectedParts(current.parts)
            if not parts then status.Text=err;return end
            updateMembership(parts)
        end,true)
        click(content,"Select all "..#current.parts.." group Parts",function() Selection:Set(current.parts) end)
        click(content,"Remove selected Parts from group",function()
            local selected={};for _,part in ipairs(Selection:Get()) do selected[part]=true end
            local remaining={};for _,part in ipairs(current.parts) do if not selected[part] then remaining[#remaining+1]=part end end
            if #remaining==#current.parts then status.Text="Select group members to remove";return end
            if #remaining==0 then status.Text="Use Delete water group to remove all members";return end
            updateMembership(remaining)
        end)
        click(content,"Refresh geometry",function() renderEditor();requestPreview() end)
        local replaced,transferred=0,0
        for _,part in ipairs(current.parts) do
            for _,child in ipairs(part:GetChildren()) do
                if topVisual(part,child) and not liveVisual(child) then replaced+=1 end
            end
            if Collection:HasTag(part,Profile.Tag) and part:GetAttribute(Profile.GroupAttribute)~=current.id then transferred+=1 end
        end
        if replaced>0 or transferred>0 then
            label(content,"Save replaces "..replaced.." old top-face visual(s) and moves "..transferred.." Part(s) from other water groups. Undo is available.",62)
        end
        label(content,"SETTINGS",23)
        local fields,colorRefreshers={},{}
        local function refreshFields()
            for key,box in pairs(fields) do box.Text=tostring(current.profile[key]) end
            for _,refresh in ipairs(colorRefreshers) do refresh() end
        end
        local function change(field,value)
            if target~=current or Run:IsRunning() then return end
            current.profile[field[1]]=value;refreshFields();markDirty();requestPreview()
        end
        for index,section in ipairs(Profile.Sections) do
            local group=Instance.new("Frame");group.BackgroundTransparency=1;group.Size=UDim2.new(1,0,0,0);group.AutomaticSize=Enum.AutomaticSize.Y;group.LayoutOrder=#content:GetChildren();group.Parent=content;stack(group,4)
            local heading=text(group,"TextButton",(index==1 and "▾  " or "▸  ")..section.name,30);heading.TextXAlignment=Enum.TextXAlignment.Left
            local body=Instance.new("Frame");body.Size=UDim2.new(1,0,0,0);body.AutomaticSize=Enum.AutomaticSize.Y;body.BackgroundTransparency=1;body.LayoutOrder=1;body.Parent=group;stack(body,3);body.Visible=index==1
            heading.Activated:Connect(function() body.Visible=not body.Visible;heading.Text=(body.Visible and "▾  " or "▸  ")..section.name end)
            for _,field in ipairs(section.fields) do
                if type(field[3])=="string" then
                    local refresh=Palette.Create(body,(field[2]:gsub(" · HEX","")),
                        function() return Profile.Color(current.profile[field[1]]) end,
                        function(color) change(field,Palette.Hex(color)) end,
                        function() return target==current and not Run:IsRunning() and current or nil end,
                        {panel=panel,text=fg,background=bg,accent=primary})
                    colorRefreshers[#colorRefreshers+1]=refresh
                else
                    local row=Instance.new("Frame");row.BackgroundTransparency=1;row.Size=UDim2.new(1,0,0,28);row.LayoutOrder=#body:GetChildren();row.Parent=body
                    local title=label(row,field[2],28);title.Size=UDim2.new(0.58,0,1,0);title.TextWrapped=false;title.TextTruncate=Enum.TextTruncate.AtEnd
                    local box=text(row,"TextBox",tostring(current.profile[field[1]]),28);box.ClearTextOnFocus=false;fields[field[1]]=box
                    box.Position=UDim2.new(0.58,25,0,0);box.Size=UDim2.new(0.42,-50,1,0)
                    local minus=text(row,"TextButton","−",28);minus.Position=UDim2.new(0.58,0,0,0);minus.Size=UDim2.fromOffset(23,28)
                    local plus=text(row,"TextButton","+",28);plus.Position=UDim2.new(1,-23,0,0);plus.Size=UDim2.fromOffset(23,28)
                    local function increment(direction)
                        local n=math.clamp(current.profile[field[1]]+direction*field[6],field[4],field[5]);change(field,math.round(n*1000)/1000)
                    end
                    minus.Activated:Connect(function() increment(-1) end);plus.Activated:Connect(function() increment(1) end)
                    box.FocusLost:Connect(function()
                        local value=Profile.ParseField(field,box.Text)
                        if value==nil then status.Text="Invalid: "..field[2];box.Text=tostring(current.profile[field[1]]);return end
                        if value~=current.profile[field[1]] then change(field,value) end
                    end)
                end
            end
        end
        local presetHeading=text(content,"TextButton","▸  Presets",32)
        local presets=Instance.new("Frame");presets.BackgroundTransparency=1;presets.Size=UDim2.new(1,0,0,0);presets.AutomaticSize=Enum.AutomaticSize.Y;presets.LayoutOrder=#content:GetChildren();presets.Parent=content;stack(presets,4);presets.Visible=false
        presetHeading.Activated:Connect(function() presets.Visible=not presets.Visible;presetHeading.Text=presets.Visible and "▾  Presets" or "▸  Presets" end)
        local presetName=text(presets,"TextBox","River",30);presetName.ClearTextOnFocus=false
        local function presetMap() local raw=plugin:GetSetting("Game1WaterPresets_v1");return type(raw)=="table" and raw or {} end
        click(presets,"Save named preset",function()
            if #presetName.Text<1 or #presetName.Text>48 then status.Text="Preset name must be 1–48 characters";return end
            local all=presetMap();all[presetName.Text]=Profile.Normalize(current.profile);plugin:SetSetting("Game1WaterPresets_v1",all);status.Text="Preset saved"
        end)
        click(presets,"Load named preset",function()
            local p=presetMap()[presetName.Text];if not p then status.Text="Preset not found";return end
            current.profile=Profile.Normalize(p);refreshFields();markDirty();requestPreview()
        end)
        click(presets,"Reset to Preview 03 defaults",function() current.profile=Profile.Normalize();refreshFields();markDirty();requestPreview() end)
        if current.saved then
            local confirm=false
            local delete
            delete=click(content,"Delete water group…",function()
                if not confirm then confirm=true;delete.Text="Confirm delete water group";return end
                local group=savedGroups()[current.id]
                if group then revision+=1;detachViews(group.parts);remove(group.parts) end
                renderList();requestPreview();status.Text="Water removed · original properties restored"
            end)
        end
    end
    action.Activated:Connect(function()
        if not guard() then return end
        if not target then
            previewEnabled=not previewEnabled;action.Text=previewEnabled and "Preview · ON" or "Preview · OFF";requestPreview();return
        end
        local ok,reason=checkSurface(target.parts)
        if not ok then status.Text=reason;return end
        local previous=savedGroups()[target.id]
        revision+=1
        detachViews(target.parts)
        apply(target.parts,Profile.Normalize(target.profile),target.id,target.name,previous and previous.parts)
        lastProfile=Profile.Normalize(target.profile)
        target.saved=true;target.dirty=false
        renderEditor();requestPreview();status.Text="Saved · "..#target.parts.." Parts · Save Place"..(target.overlap and " · overlap may flicker" or "")
    end)
    button.Click:Connect(function() dock.Enabled=not dock.Enabled end)
    dock:GetPropertyChangedSignal("Enabled"):Connect(function()
        button:SetActive(dock.Enabled)
        if dock.Enabled then renderList();requestPreview() else target=nil;revision+=1;stopPreview() end
    end)
    local function onHistory() if dock.Enabled and not Run:IsRunning() then renderList();requestPreview() end end
    local undo=History.OnUndo:Connect(onHistory)
    local redo=History.OnRedo:Connect(onHistory)
    plugin.Unloading:Connect(function() unloaded=true;revision+=1;stopPreview();undo:Disconnect();redo:Disconnect() end)
    if dock.Enabled then renderList();requestPreview() end
end
return Tuner
