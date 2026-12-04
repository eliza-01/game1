-- M755a: explicit static landmark authoring, independent of placement appearance.
-- No reparenting, geometry edits, global streaming radius changes or Runtime UI.
local Collection = game:GetService("CollectionService")
local Range = {}
local HIDE, FULL, TAG = "Game1ExtraRangeHide", "Game1ExtraRangeFull", "Game1ExtraRangeVisual"
local RESIDENT = "Game1ExtraResidentPrevious"
local LIMIT = 32
local PARTS = {Part=true,MeshPart=true,WedgePart=true,CornerWedgePart=true,TrussPart=true,
    UnionOperation=true,IntersectOperation=true,NegateOperation=true}
local function managed(obj)
    local cur=obj
    while cur and cur~=workspace do
        if cur.Name=="Game1Authoring" or cur.Name=="Plots" or cur.Name=="_Game1LocalHitEffects"
            or cur:GetAttribute("Game1DecoAssetSlug")~=nil or cur:GetAttribute("Game1DecoInstanceId")~=nil
            or cur:GetAttribute("Game1RealEstateSlug")~=nil or cur:GetAttribute("Game1MnpcKind")~=nil
            or cur:GetAttribute("CharacterOwnerUserId")~=nil
            or cur:GetAttribute("LandscapeAuthoringTool")=="Game1LandscapePainter"
            or cur:GetAttribute("AuthoringTool")=="Game1LandscapePainter"
            or (cur:IsA("Model") and cur:FindFirstChildOfClass("PackageLink")) then return true end
        cur=cur.Parent
    end
    return false
end
local function flame(obj)
    return obj:IsA("Fire") or (obj:IsA("ParticleEmitter") and obj:GetAttribute("Game1BlockFire")==true)
end
local function target(obj)
    if not obj or not obj:IsDescendantOf(workspace) then return nil,"Select an authored static object in Workspace" end
    -- Attachment selection is convenient for Fire Tuner's direction anchor.
    if obj:IsA("Attachment") then
        local found
        for _,child in ipairs(obj:GetChildren()) do
            if flame(child) then
                if found then return nil,"Select an individual Fire / ParticleEmitter" end
                found=child
            end
        end
        if found then obj=found end
    end
    if managed(obj) then return nil,"Registered / managed assets: use existing Extra and LOD Manager; per-placement LOD is not ready" end
    if obj:IsA("Model") then return obj,"model" end
    if obj:IsA("BasePart") then
        if not PARTS[obj.ClassName] or not obj.Anchored then return nil,"Only anchored static scenery Parts are supported" end
        if Collection:HasTag(obj,"Game1WaterSurface") then return obj,"water" end
        for _,child in ipairs(obj:GetChildren()) do
            if child:IsA("Decal") or child:IsA("SurfaceGui") or child:IsA("BillboardGui") then
                return nil,"Part has independently rendered decals/UI; use a simple landmark mesh or Water Tuner surface"
            end
        end
        return obj,"part"
    end
    if obj:IsA("Light") or flame(obj) then
        local part=obj:FindFirstAncestorWhichIsA("BasePart")
        if not part or not PARTS[part.ClassName] or not part.Anchored or obj:FindFirstAncestorWhichIsA("Bone") then
            return nil,"Select a static effect on an anchored Part / Attachment (not a moving rig)"
        end
        if obj:IsA("Light") then return obj,"light" end
        return obj,"fire"
    end
    return nil,"Select Part, MeshPart, Light, Fire, Block Fire or a landmark Model"
end
local function staticModel(model)
    if managed(model) then return false,"Managed model cannot be made persistent here" end
    local cur=model.Parent
    while cur and cur~=workspace do
        if not cur:IsA("Folder") then return false,"Landmark Model must be under Workspace or Folders, not another Model" end
        cur=cur.Parent
    end
    local count=0
    for _,obj in ipairs(model:GetDescendants()) do
        if managed(obj) or obj:IsA("BaseScript") or obj:IsA("ModuleScript") or obj:IsA("Humanoid") then return false,"Landmark must contain only unmanaged static scenery" end
        if obj:IsA("BasePart") then
            count+=1
            if not PARTS[obj.ClassName] or not obj.Anchored then return false,"All landmark Parts must be anchored static scenery" end
        end
    end
    if count==0 or count>LIMIT then return false,"Landmark must contain 1–"..LIMIT.." static Parts" end
    return true,count
end
local function integer(text)
    local n=tonumber(text)
    if n and n%1==0 and n>=20 and n<=10000 then return n end
    return nil
end
function Range.Validate(kind,full,hide)
    hide=integer(hide)
    if not hide then return nil,"Hide must be integer studs, 20–10000" end
    if kind=="water" then
        full=integer(full)
        if not full or hide-full<25 then return nil,"Water FULL must be ≥20, at least 25 studs before Hide" end
    else full=nil end
    return {full=full,hide=hide}
end
function Range.Install(plugin,toolbar,selection,run,history)
    local button=toolbar:CreateButton("Extra Range","Individual static landmark / water / fire / light distances","","Extra Range")
    local widget=plugin:CreateDockWidgetPluginGui("Game1ExtraRange_v1",DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right,false,false,360,540,290,360))
    widget.Title="Extra · Landmark range"
    local bg=Color3.fromRGB(25,31,39)
    local panel=Color3.fromRGB(42,53,64)
    local fg=Color3.fromRGB(230,237,241)
    local yellow=Color3.fromRGB(238,193,85)
    local red=Color3.fromRGB(233,107,99)
    local scroll=Instance.new("ScrollingFrame")
    scroll.Size=UDim2.fromScale(1,1);scroll.BackgroundColor3=bg;scroll.BorderSizePixel=0
    scroll.CanvasSize=UDim2.new();scroll.AutomaticCanvasSize=Enum.AutomaticSize.Y;scroll.ScrollBarThickness=6;scroll.Parent=widget
    local padding=Instance.new("UIPadding",scroll)
    padding.PaddingLeft=UDim.new(0,10);padding.PaddingRight=UDim.new(0,10);padding.PaddingTop=UDim.new(0,10)
    local layout=Instance.new("UIListLayout",scroll);layout.Padding=UDim.new(0,7);layout.SortOrder=Enum.SortOrder.LayoutOrder
    local order=0
    local function text(class,value,height,color)
        order+=1
        local obj=Instance.new(class)
        obj.Size=UDim2.new(1,-6,0,height);obj.LayoutOrder=order;obj.BorderSizePixel=0
        obj.BackgroundColor3=panel;obj.TextColor3=color or fg;obj.TextSize=15;obj.Font=Enum.Font.SourceSans
        obj.TextWrapped=true;obj.Text=value
        if class=="TextLabel" then obj.BackgroundTransparency=1;obj.TextXAlignment=Enum.TextXAlignment.Left end
        if class=="TextBox" then obj.ClearTextOnFocus=false end
        obj.Parent=scroll;return obj
    end
    local selected=text("TextLabel","Select an object in Explorer",50)
    local mode=text("TextLabel","",50)
    local fullLabel=text("TextLabel","FULL → static · studs",22,yellow)
    local full=text("TextBox","180",34,yellow)
    local hideLabel=text("TextLabel","HIDE / OFF · studs",22,red)
    local hide=text("TextBox","400",34,red)
    local bars=Instance.new("Frame");order+=1;bars.LayoutOrder=order;bars.Size=UDim2.new(1,-6,0,9);bars.BackgroundColor3=red;bars.BorderSizePixel=0;bars.Parent=scroll
    local yellowBar=Instance.new("Frame",bars);yellowBar.BackgroundColor3=yellow;yellowBar.BorderSizePixel=0
    local previewStatus=text("TextLabel","",44,yellow)
    previewStatus.Visible=false
    local zones=text("TextButton","Show range zones",30)
    local apply=text("TextButton","Apply Range",36);apply.BackgroundColor3=Color3.fromRGB(36,95,96)
    local clear=text("TextButton","Reset to defaults",32)
    local note=text("TextLabel","",110)
    local status=text("TextLabel","",74)
    local current,kind
    local previews={}
    local showZones=false
    local function clearZones()
        for _,item in ipairs(previews) do item:Destroy() end
        table.clear(previews)
    end
    local function drawZones(r)
        clearZones()
        if not showZones or not r or not current or kind=="model" or not widget.Enabled or run:IsRunning() then return end
        local part=current:IsA("BasePart") and current or current:FindFirstAncestorWhichIsA("BasePart")
        if not part then return end
        local core=game:GetService("CoreGui")
        -- The box is the conservative bounding volume of a surface-distance
        -- zone (rounded corners are not depicted). Point emitters use spheres.
        local surface=kind=="water" or kind=="part" or (current:IsA("SurfaceLight") and current.Parent==part)
        local offset=CFrame.identity
        if not surface and current.Parent:IsA("Attachment") then
            offset=part.CFrame:ToObjectSpace(CFrame.new(current.Parent.WorldPosition))
        end
        -- Render the outer band first, then the inner band on top.
        for index,band in ipairs({{r.hide,red},{r.full,yellow}}) do
            if band[1] then
                local adorn=Instance.new(surface and "BoxHandleAdornment" or "SphereHandleAdornment")
                adorn.Name="Game1ExtraRangePreview";adorn.Archivable=false;adorn.Adornee=part
                adorn.Color3=band[2];adorn.Transparency=0.75;adorn.AlwaysOnTop=true;adorn.ZIndex=index;adorn.CFrame=offset
                -- With a large radius, the editor camera may be inside the
                -- volume. Render both faces rather than culling its interior.
                adorn.DoubleSided=true
                if surface then adorn.Size=part.Size+Vector3.new(2*band[1],2*band[1],2*band[1])
                else adorn.Radius=band[1] end
                adorn.Parent=core
                table.insert(previews,adorn)
            end
        end
    end
    local function graph()
        local r,problem=Range.Validate(kind,full.Text,hide.Text)
        local editing=current~=nil and kind~="model"
        -- Preview each valid draft boundary even while the pair is invalid.
        -- Apply still requires the complete validated pair.
        local draftFull=kind=="water" and integer(full.Text) or nil
        local draftHide=integer(hide.Text)
        local fraction=draftFull and draftHide and math.min(1,draftFull/draftHide) or 0
        yellowBar.Size=UDim2.fromScale(fraction,1)
        previewStatus.Visible=editing and r==nil
        previewStatus.Text=previewStatus.Visible and (problem.." · Preview only") or ""
        drawZones(editing and {full=draftFull,hide=draftHide} or nil)
    end
    full:GetPropertyChangedSignal("Text"):Connect(graph);hide:GetPropertyChangedSignal("Text"):Connect(graph)
    local function refresh()
        local items=selection:Get()
        local reason
        current,kind=nil,nil
        if #items==1 then current,reason=target(items[1]) else reason="Select one object to edit its range" end
        if current then kind=reason end
        selected.Text=current and current:GetFullName() or reason
        local model=kind=="model"
        local water=kind=="water"
        local valid=current~=nil
        full.Visible=water;fullLabel.Visible=water
        hide.Visible=valid and not model;hideLabel.Visible=hide.Visible;bars.Visible=hide.Visible;zones.Visible=hide.Visible
        clearZones()
        previewStatus.Visible=false;previewStatus.Text=""
        apply.Visible=valid;clear.Visible=valid
        status.Text=""
        if not valid then
            mode.Text="Appearance: use Set Extra / Restore Standard as before."
            note.Text="For a volcano, select each static lava Part, Light or Block Fire separately. Select a small standalone Model to retain it through Roblox streaming."
            return
        end
        if model then
            local ok,detail=staticModel(current)
            mode.Text=ok and (tostring(detail).." anchored Parts · "..current.ModelStreamingMode.Name) or tostring(detail)
            apply.Text="Keep landmark resident";clear.Text="Restore streaming mode"
            note.Text="Persistent keeps the whole selected small Model on every client. Use only for rare landmarks, not a city or registered asset. No automatic reparenting."
        else
            local active=current:GetAttribute(HIDE)~=nil
            mode.Text=(active and "Range override · ON\n" or "Range override · inherited\n")..(water and "Water · FULL animation → flat → hidden" or "Static "..kind.." · enabled → disabled")
            local storedHide=current:GetAttribute(HIDE)
            local defaultFull=water and math.max(20,math.min(180,(storedHide or 400)-25)) or 180
            full.Text=tostring(current:GetAttribute(FULL) or defaultFull)
            hide.Text=tostring(storedHide or (kind=="light" and 80 or kind=="fire" and 100 or 400))
            apply.Text="Apply Range";clear.Text="Reset to defaults"
            note.Text="Distance is a client visibility limit, not a physical unload or light illumination radius. Roblox may stream out the carrier earlier; use a small resident landmark Model if required."
        end
        graph()
    end
    local function mutate(reset)
        if run:IsRunning() then status.Text="Stop Play first";return end
        local items=selection:Get()
        local obj,actual=target(#items==1 and items[1] or nil)
        if not obj or obj~=current or actual~=kind then refresh();status.Text="Selection changed; review and apply again";return end
        local values,problem
        if kind=="model" then
            if not reset then
                local ok,detail=staticModel(obj)
                if not ok then status.Text=detail;return end
            end
        elseif not reset then
            values,problem=Range.Validate(kind,full.Text,hide.Text)
            if not values then status.Text=problem;return end
        end
        local recording=history:TryBeginRecording("ExtraRange","Extra Range")
        if not recording then status.Text="Undo recording unavailable";return end
        if kind=="model" then
            if reset then
                local previous=obj:GetAttribute(RESIDENT)
                if type(previous)=="string" then
                    local restored=Enum.ModelStreamingMode[previous]
                    if restored then obj.ModelStreamingMode=restored end
                    obj:SetAttribute(RESIDENT,nil)
                end
            else
                if obj:GetAttribute(RESIDENT)==nil then obj:SetAttribute(RESIDENT,obj.ModelStreamingMode.Name) end
                obj.ModelStreamingMode=Enum.ModelStreamingMode.Persistent
            end
        elseif reset then
            obj:SetAttribute(FULL,nil);obj:SetAttribute(HIDE,nil)
            if obj:IsA("BasePart") then Collection:RemoveTag(obj,TAG) end
        else
            obj:SetAttribute(FULL,values.full);obj:SetAttribute(HIDE,values.hide)
            if obj:IsA("BasePart") then Collection:AddTag(obj,TAG) end
        end
        history:FinishRecording(recording,Enum.FinishRecordingOperation.Commit)
        refresh();status.Text=reset and "Defaults restored. Save Place." or "Saved on this instance. Save Place."
    end
    zones.Activated:Connect(function()
        showZones=not showZones
        zones.Text=showZones and "Hide range zones (approx. surface bounds)" or "Show range zones"
        graph()
    end)
    apply.Activated:Connect(function() mutate(false) end)
    clear.Activated:Connect(function() mutate(true) end)
    button.Click:Connect(function() widget.Enabled=not widget.Enabled;if widget.Enabled then refresh() end end)
    selection.SelectionChanged:Connect(function() if widget.Enabled then refresh() end end)
    widget:GetPropertyChangedSignal("Enabled"):Connect(function()
        button:SetActive(widget.Enabled)
        if widget.Enabled then refresh() else clearZones() end
    end)
    plugin.Unloading:Connect(clearZones)
    if widget.Enabled then refresh() end
end
return Range
