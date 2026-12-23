-- Monster Tint Lab v4 | Studio plugin, no runtime scripts injected.
return function(services)
local plugin = services.plugin
local Selection = game:GetService("Selection")
local History = game:GetService("ChangeHistoryService")
local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")
local toolbar = services.toolbar
local toggle = toolbar:CreateButton("Monster Tint Lab", "Monster appearance and atlas editor", "", "Tint Lab")
toggle.ClickableWhenViewportHidden = true
local widget = plugin:CreateDockWidgetPluginGuiAsync("Game1_MonsterTintLab_v4", DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, true, 490, 720, 340, 400))
widget.Title = "Monster Tint Lab · Profiles"
local function rgb(r,g,b) return Color3.fromRGB(r,g,b) end
local bg, panel, fg, muted, accent = rgb(25,27,31),rgb(43,46,53),rgb(235,238,245),rgb(159,168,181),rgb(65,125,205)
local function new(class, parent, props)
    local o = Instance.new(class)
    for k,v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function rounded(o) new("UICorner",o,{CornerRadius=UDim.new(0,5)}) end
local root = new("Frame",widget,{Size=UDim2.fromScale(1,1),BackgroundColor3=bg,BorderSizePixel=0})
local function label(parent,text,pos,size,color)
    return new("TextLabel",parent,{Position=pos,Size=size,BackgroundTransparency=1,Text=text,TextColor3=color or fg,TextSize=13,Font=Enum.Font.Gotham,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd})
end
local status = label(root,"Select MeshPart / Model in Explorer",UDim2.fromOffset(10,4),UDim2.new(1,-20,0,42),muted)
status.TextWrapped=true; status.TextTruncate=Enum.TextTruncate.None; status.TextYAlignment=Enum.TextYAlignment.Top
local function btn(parent,text,pos,size,color)
    local o=new("TextButton",parent,{Position=pos,Size=size,BackgroundColor3=color or panel,BorderSizePixel=0,TextColor3=fg,TextSize=12,Font=Enum.Font.GothamMedium,Text=text})
    rounded(o); return o
end
local tabbar=new("Frame",root,{Position=UDim2.fromOffset(8,50),Size=UDim2.new(1,-16,0,30),BackgroundTransparency=1})
local pixelTab=btn(tabbar,"Atlas profiles",UDim2.fromScale(0,0),UDim2.new(.5,-3,1,0),accent)
local nativeTab=btn(tabbar,"Native tools",UDim2.new(.5,3,0,0),UDim2.new(.5,-3,1,0))
local function page()
    local o=new("ScrollingFrame",root,{Position=UDim2.fromOffset(8,88),Size=UDim2.new(1,-16,1,-144),BackgroundTransparency=1,BorderSizePixel=0,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollBarThickness=6})
    new("UIListLayout",o,{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,5)})
    new("UIPadding",o,{PaddingRight=UDim.new(0,9),PaddingBottom=UDim.new(0,10)})
    return o
end
local nativePage,pixelPage=page(),page(); nativePage.Visible=false
local footer=new("Frame",root,{Position=UDim2.new(0,8,1,-49),Size=UDim2.new(1,-16,0,40),BackgroundTransparency=1})
local originalButton=btn(footer,"Show source",UDim2.fromScale(0,0),UDim2.new(1/3,-4,1,0))
local resetButton=btn(footer,"Reset recipe",UDim2.new(1/3,2,0,0),UDim2.new(1/3,-4,1,0))
local applyButton=btn(footer,"Apply native",UDim2.new(2/3,4,0,0),UDim2.new(1/3,-4,1,0),accent)
local registerVariant=btn(footer,"Save profile",UDim2.new(2/3,4,0,0),UDim2.new(1/3,-4,1,0),accent)
applyButton.Visible=false
local rows, defaults, values = {},{},{}
local targets, journal, created = {},{},{}
local pixelChanges, images, prepared = {},{},{}
local busy, cancelled, pending, comparing, unloading = false,false,false,false,false
local nativeDirty=false
local atlasEntries, atlasStats = {}, nil
local atlasDirty, atlasScheduled = false, false
local lastRenderParams
local selectionEpoch = 0
local registry = require(script.Parent.StudioMonsterEvolutionRegistration).new(services)
local registryBusy = false
local loadedVariant, profileInfo
local refreshProfileUI, refreshSelectionProfiles
local previewError
local requestAtlasRender
local commitProfile, pendingSave
local activeDrag, dragInput, dragStateConnection, dragHeartbeat
local dragOverlay = new("Frame",root,{Size=UDim2.fromScale(1,1),BackgroundTransparency=1,Active=true,Visible=false,ZIndex=100})
local function stopDrag()
    if dragHeartbeat then dragHeartbeat:Disconnect(); dragHeartbeat=nil end
    if dragStateConnection then dragStateConnection:Disconnect(); dragStateConnection=nil end
    activeDrag=nil; dragInput=nil; dragOverlay.Visible=false
end
local function trackDrag(input,update)
    stopDrag()
    activeDrag=update; dragInput=input; dragOverlay.Visible=true
    dragStateConnection=input:GetPropertyChangedSignal("UserInputState"):Connect(function()
        if input.UserInputState==Enum.UserInputState.End or input.UserInputState==Enum.UserInputState.Cancel then
            if activeDrag then activeDrag() end
            stopDrag()
        end
    end)
    update()
    dragHeartbeat=RunService.Heartbeat:Connect(function()
        if not widget.Enabled or unloading then stopDrag(); return end
        if input.UserInputState==Enum.UserInputState.End or input.UserInputState==Enum.UserInputState.Cancel then stopDrag(); return end
        update()
    end)
end
local function endMouseDrag(input)
    if input.UserInputType==Enum.UserInputType.MouseButton1 and activeDrag then activeDrag(); stopDrag() end
end
dragOverlay.InputEnded:Connect(endMouseDrag)
root.InputEnded:Connect(endMouseDrag)
widget.WindowFocusReleased:Connect(stopDrag)
widget:GetPropertyChangedSignal("Enabled"):Connect(stopDrag)
local function report(text)
    local name=loadedVariant and loadedVariant.tier
    status.Text=(name and (name:sub(1,1):upper()..name:sub(2).." · ") or "")..text
end
local function warnError(context,err) warn("[Monster Tint Lab v4] "..context..": "..tostring(err)) end
local function summary() return string.format("%d MeshPart(s) | %d with SurfaceAppearance",#targets,(function() local n=0 for _,r in ipairs(targets) do if r.sa then n=n+1 end end return n end)()) end
local function setProp(o,k,v)
    if o[k]==v then return end
    if not journal[o] then journal[o]={} end
    if journal[o][k]==nil then journal[o][k]=o[k] end
    o[k]=v
end
local function restoreNative()
    for o,props in pairs(journal) do
        if o.Parent then
            for k,v in pairs(props) do
                local ok,e=pcall(function() o[k]=v end)
                if not ok then warnError("restore "..k,e) end
            end
        end
    end
    for _,sa in pairs(created) do sa:Destroy() end
    journal={}; created={}
end
local function cleanupPixel()
    atlasEntries={}; atlasStats=nil; lastRenderParams=nil
    for i=#pixelChanges,1,-1 do
        local c=pixelChanges[i]
        local ok,e=pcall(function()
            if c.replacement then
                c.replacement:Destroy()
                if c.mesh.Parent and c.original then c.original.Parent=c.mesh end
            elseif c.mesh.Parent then c.mesh.TextureContent=c.originalContent end
        end)
        if not ok then warnError("restore pixel preview",e) end
    end
    pixelChanges={}
    for _,sa in ipairs(prepared) do sa:Destroy() end
    prepared={}
    for _,im in ipairs(images) do im:Destroy() end
    images={}
end
local function capture()
    targets={}
    local seen={}
    local function add(o)
        if o:IsA("SurfaceAppearance") then o=o.Parent end
        if o and o:IsA("MeshPart") and not seen[o] then
            seen[o]=true; table.insert(targets,{mesh=o,sa=o:FindFirstChildOfClass("SurfaceAppearance")})
        end
    end
    for _,o in ipairs(Selection:Get()) do
        add(o)
        for _,d in ipairs(o:GetDescendants()) do add(d) end
    end
    report(summary())
end
local function assetUri(s)
    s=s:match("^%s*(.-)%s*$")
    if s=="-" then return "" end
    if s:match("^%d+$") then return "rbxassetid://"..s end
    assert(s:match("^rbxassetid://%d+$") or s:match("^rbxasset://") or s:match("^https?://"),"Use asset ID / URI or - to clear")
    return s
end
local function colorFromHex(s)
    s=s:gsub("#","")
    assert(#s==6 and s:match("^%x+$"),"Expected RRGGBB")
    return Color3.fromHex(s)
end
local function tint() return Color3.fromHSV((values.nHue%360)/360,values.nSat/100,values.nVal/100) end
local mapKeys={colorMap="ColorMap",normalMap="NormalMap",roughnessMap="RoughnessMap",metalnessMap="MetalnessMap"}
local function hasSurfaceOverrides()
    return values.nTint or values.alpha~="Keep" or values.filter~="Keep" or values.emStrength~="" or values.emTint~="" or values.emMask~="" or values.colorMap~="" or values.normalMap~="" or values.roughnessMap~="" or values.metalnessMap~=""
end
local function getSurface(r)
    if r.sa then return r.sa end
    if created[r.mesh] then return created[r.mesh] end
    local sa=Instance.new("SurfaceAppearance")
    local ok,e=pcall(function()
        sa.Name="TintLab_SurfaceAppearance"
        -- Preserve the existing texture when testing native tint / PBR settings.
        if r.mesh.TextureID~="" then sa.ColorMap=r.mesh.TextureID end
        sa.Parent=r.mesh
    end)
    if not ok then sa:Destroy(); error(e) end
    created[r.mesh]=sa
    return sa
end
local function writeNative()
    local applied,failed=0,0
    for _,r in ipairs(targets) do
        local m=r.mesh
        if m.Parent then
            local ok,e=pcall(function()
                if values.baseColor~="" then setProp(m,"Color",colorFromHex(values.baseColor)) end
                if values.texture~="" then local uri=assetUri(values.texture); setProp(m,"TextureContent",uri=="" and Content.none or Content.fromUri(uri)) end
                if values.material~="" then
                    local mat=Enum.Material[values.material]; assert(mat,"Unknown Material")
                    setProp(m,"Material",mat)
                end
                if values.variant~="" then setProp(m,"MaterialVariant",values.variant=="-" and "" or values.variant) end
                if values.transparency~="" then setProp(m,"Transparency",math.clamp(assert(tonumber(values.transparency),"Transparency must be a number"),0,1)) end
                if values.reflectance~="" then setProp(m,"Reflectance",math.clamp(assert(tonumber(values.reflectance),"Reflectance must be a number"),0,1)) end
                if values.shadow~="Keep" then setProp(m,"CastShadow",values.shadow=="On") end
                if values.double~="Keep" then setProp(m,"DoubleSided",values.double=="On") end
                if hasSurfaceOverrides() then
                    local sa=getSurface(r)
                    if values.nTint then setProp(sa,"Color",tint()) end
                    if values.alpha~="Keep" then setProp(sa,"AlphaMode",Enum.AlphaMode[values.alpha]) end
                    if values.filter~="Keep" then setProp(sa,"ResampleMode",Enum.ResamplerMode[values.filter]) end
                    for key,prop in pairs(mapKeys) do if values[key]~="" then setProp(sa,prop,assetUri(values[key])) end end
                    if values.emMask~="" then
                        local uri=assetUri(values.emMask)
                        setProp(sa,"EmissiveMaskContent",uri=="" and Content.none or Content.fromUri(uri))
                    end
                    if values.emStrength~="" then setProp(sa,"EmissiveStrength",math.max(0,assert(tonumber(values.emStrength),"Strength must be numeric"))) end
                    if values.emTint~="" then setProp(sa,"EmissiveTint",colorFromHex(values.emTint)) end
                end
            end)
            if ok then applied=applied+1 else failed=failed+1; warnError(m:GetFullName(),e) end
        end
    end
    report(string.format("Native: %d/%d | errors: %d | %s",applied,#targets,failed,values.nTint and ("#"..tint():ToHex()) or "tint unchanged"))
    return failed==0 and applied==#targets
end
local function nativeUpdate(rebuild)
    if busy or registryBusy or unloading then return end
    atlasDirty=false
    cleanupPixel()
    if rebuild or comparing then restoreNative() end
    comparing=false; originalButton.Text="Show source"
    nativeDirty=true
    writeNative()
end
local function section(parent,text)
    local order=#parent:GetChildren()
    local o=label(parent,text,UDim2.fromOffset(0,0),UDim2.new(1,0,0,28),rgb(115,170,245))
    o.LayoutOrder=order; o.Font=Enum.Font.GothamBold; return o
end
local function note(parent,text,height)
    local order=#parent:GetChildren()
    local o=label(parent,text,UDim2.fromOffset(0,0),UDim2.new(1,0,0,height or 40),muted)
    o.LayoutOrder=order; o.TextWrapped=true; o.TextTruncate=Enum.TextTruncate.None; return o
end
local function row(parent,height)
    return new("Frame",parent,{Size=UDim2.new(1,0,0,height),BackgroundTransparency=1,LayoutOrder=#parent:GetChildren()})
end
local function refresh()
    for k,r in pairs(rows) do r.draw(values[k]) end
end
local function define(key,default,draw) defaults[key]=default; values[key]=default; rows[key]={draw=draw} end
local function field(parent,key,title,hint,default,isNative)
    local f=row(parent,32)
    label(f,title,UDim2.fromOffset(0,0),UDim2.new(.45,-3,1,0))
    local box=new("TextBox",f,{Position=UDim2.new(.45,0,0,0),Size=UDim2.new(.55,0,1,0),BackgroundColor3=panel,BorderSizePixel=0,TextColor3=fg,PlaceholderColor3=muted,TextSize=13,Font=Enum.Font.Gotham,ClearTextOnFocus=false,Text=default,PlaceholderText=hint or "Keep original"})
    rounded(box)
    define(key,default,function(v) box.Text=v end)
    box.FocusLost:Connect(function()
        if busy or registryBusy then box.Text=values[key]; return end
        if box.Text==values[key] then return end
        values[key]=box.Text
        if isNative then nativeUpdate(true) end
    end)
end
local function choice(parent,key,title,options,default,isNative)
    local f=row(parent,30)
    label(f,title,UDim2.fromOffset(0,0),UDim2.new(.45,-3,1,0))
    local b=btn(f,tostring(default),UDim2.new(.45,0,0,0),UDim2.new(.55,0,1,0))
    define(key,default,function(v) b.Text=type(v)=="boolean" and (v and "On" or "Off") or tostring(v) end)
    b.Activated:Connect(function()
        if registryBusy or (busy and isNative) or (not isNative and nativeDirty) then return end
        local i=table.find(options,values[key]) or 1
        values[key]=options[i%#options+1]; rows[key].draw(values[key])
        if isNative then nativeUpdate(true) else requestAtlasRender() end
    end)
    rows[key].draw(default)
end
local function slider(parent,key,title,min,max,step,default,isNative)
    local f=row(parent,48)
    label(f,title,UDim2.fromOffset(0,0),UDim2.new(1,-90,0,22))
    local input=new("TextBox",f,{Position=UDim2.new(1,-77,0,0),Size=UDim2.fromOffset(77,23),BackgroundColor3=panel,BorderSizePixel=0,TextColor3=fg,TextSize=13,Font=Enum.Font.Gotham,ClearTextOnFocus=false,Text=tostring(default)})
    rounded(input)
    local bar=btn(f,"",UDim2.fromOffset(0,30),UDim2.new(1,0,0,13)); bar.AutoButtonColor=false
    local fill=new("Frame",bar,{Size=UDim2.fromScale(0,1),BackgroundColor3=accent,BorderSizePixel=0,Active=false}); rounded(fill)
    local thumb=new("Frame",bar,{AnchorPoint=Vector2.new(.5,.5),Position=UDim2.fromScale(0,.5),Size=UDim2.fromOffset(8,19),BackgroundColor3=fg,BorderSizePixel=0,Active=false}); rounded(thumb)
    define(key,default,function(v)
        if not input:IsFocused() then input.Text=string.format("%.3g",v) end; local t=(v-min)/(max-min)
        fill.Size=UDim2.fromScale(t,1); thumb.Position=UDim2.fromScale(t,.5)
    end)
    local function change(n)
        if registryBusy or (busy and isNative) or (not isNative and nativeDirty) then return end
        n=math.clamp(math.round(n/step)*step,min,max)
        if n==values[key] then return end
        values[key]=n; rows[key].draw(n)
        if isNative then
            values.nTint=true
            if key=="nHue" and values.nSat==0 then values.nSat=100 end
            refresh(); nativeUpdate(false)
        else requestAtlasRender()
        end
    end
    local function update()
        local x=widget:GetRelativeMousePosition().X-(bar.AbsolutePosition.X-root.AbsolutePosition.X)
        if bar.AbsoluteSize.X>0 then change(min+(max-min)*math.clamp(x/bar.AbsoluteSize.X,0,1)) end
    end
    bar.InputBegan:Connect(function(event)
        if event.UserInputType==Enum.UserInputType.MouseButton1 then trackDrag(event,update) end
    end)
    bar.InputEnded:Connect(endMouseDrag)
    if not isNative then
        input:GetPropertyChangedSignal("Text"):Connect(function()
            if not input:IsFocused() then return end
            local n=tonumber(input.Text)
            if n and n==n and math.abs(n)<math.huge then change(n) end
        end)
    end
    input.FocusLost:Connect(function()
        local n=tonumber(input.Text)
        if n and n==n and math.abs(n)<math.huge then change(n) end
        rows[key].draw(values[key])
    end)
    rows[key].draw(default)
end
section(nativePage,"01  /  Color tint (not hue shift)")
note(nativePage,"No new image. The original atlas is multiplied by a color. Blank fields preserve the original.",38)
choice(nativePage,"nTint","Enable tint",{false,true},false,true)
slider(nativePage,"nHue","Hue (degrees)",0,360,1,0,true)
slider(nativePage,"nSat","Saturation (%)",0,100,1,0,true)
slider(nativePage,"nVal","Value (%)",0,100,1,100,true)
local blackButton=btn(row(nativePage,30),"Test black / reset tint to white",UDim2.fromScale(0,0),UDim2.fromScale(1,1))
blackButton.Activated:Connect(function()
    if busy or registryBusy then return end
    values.nTint=true; values.nSat=0; values.nVal=values.nVal==0 and 100 or 0
    refresh(); nativeUpdate(false)
end)
section(nativePage,"02  /  Mesh appearance")
field(nativePage,"baseColor","MeshPart.Color","RRGGBB", "",true)
field(nativePage,"texture","TextureID","Asset ID / -", "",true)
field(nativePage,"material","Material","e.g. Plastic, Neon", "",true)
field(nativePage,"variant","MaterialVariant","Name / -", "",true)
field(nativePage,"transparency","Transparency","0 .. 1", "",true)
field(nativePage,"reflectance","Reflectance","0 .. 1", "",true)
choice(nativePage,"shadow","CastShadow",{"Keep","On","Off"},"Keep",true)
choice(nativePage,"double","DoubleSided",{"Keep","On","Off"},"Keep",true)
section(nativePage,"03  /  SurfaceAppearance")
choice(nativePage,"alpha","AlphaMode",{"Keep","Overlay","Transparency","TintMask"},"Keep",true)
choice(nativePage,"filter","ResampleMode",{"Keep","Default","Pixelated"},"Keep",true)
field(nativePage,"colorMap","ColorMap","Asset ID / -", "",true)
field(nativePage,"normalMap","NormalMap","Asset ID / -", "",true)
field(nativePage,"roughnessMap","RoughnessMap","Asset ID / -", "",true)
field(nativePage,"metalnessMap","MetalnessMap","Asset ID / -", "",true)
section(nativePage,"04  /  Emissive (requires a mask)")
field(nativePage,"emMask","EmissiveMask","Asset ID / -", "",true)
field(nativePage,"emStrength","EmissiveStrength","e.g. 0, 1, 3", "",true)
field(nativePage,"emTint","EmissiveTint","RRGGBB", "",true)
note(nativePage,"Map changes are Studio/plugin operations; not all are writable in a published game. Apply native records one undo step. No geometry/physics changes.",55)
section(pixelPage,"01  /  Appearance profiles")
local registryStatus = note(pixelPage,"Select a complete registered monster in Edit Mode.",0)
registryStatus.AutomaticSize=Enum.AutomaticSize.Y
registryStatus.TextYAlignment=Enum.TextYAlignment.Top
local function rarityName(key) return key:sub(1,1):upper()..key:sub(2) end
local tierColors={common=rgb(200,206,216),uncommon=rgb(101,182,107),rare=rgb(88,155,245),mystic=rgb(182,122,241),immortal=rgb(230,106,96),hero=rgb(233,188,85)}
local tier = "common"
local cards={}
for i=1,3 do
    local line=row(pixelPage,48)
    for j=1,2 do
        local tile=new("Frame",line,{Position=UDim2.new((j-1)*.5,j==1 and 0 or 3,0,0),Size=UDim2.new(.5,-3,1,0),BackgroundColor3=panel,BorderSizePixel=0})
        rounded(tile)
        local open=btn(tile,"-",UDim2.fromOffset(2,2),UDim2.new(1,-58,0,24),panel)
        open.TextXAlignment=Enum.TextXAlignment.Left
        local state=label(tile,"—",UDim2.fromOffset(6,25),UDim2.new(1,-10,0,20),muted)
        local enabled=btn(tile,"—",UDim2.new(1,-55,0,3),UDim2.fromOffset(52,23),panel)
        table.insert(cards,{line=line,tile=tile,open=open,state=state,enabled=enabled})
    end
end
local profileActions=row(pixelPage,30)
local loadVariant=btn(profileActions,"Refresh / load",UDim2.fromScale(0,0),UDim2.new(.5,-3,1,0))
local sourceToggle=btn(profileActions,"Atlas details ▸",UDim2.new(.5,3,0,0),UDim2.new(.5,-3,1,0))
local profileState=note(pixelPage,"Choose a profile. Common is the normal monster's color recipe.",0)
profileState.AutomaticSize=Enum.AutomaticSize.Y
profileState.TextYAlignment=Enum.TextYAlignment.Top
local sourceDetails=note(pixelPage,"No source atlas loaded.",0)
sourceDetails.AutomaticSize=Enum.AutomaticSize.Y
sourceDetails.TextYAlignment=Enum.TextYAlignment.Top
sourceDetails.Visible=false
sourceToggle.Activated:Connect(function()
    sourceDetails.Visible=not sourceDetails.Visible
    if refreshProfileUI then refreshProfileUI() end
end)
local function registryReport(message) registryStatus.Text = tostring(message) end
local function clearVariant()
    loadedVariant=nil; profileInfo=nil; previewError=nil; pendingSave=nil
    tier="common"
    local ok, slug=pcall(registry.selectedBase)
    registryReport(if ok then slug .. " · loading profiles" else tostring(slug))
    if refreshProfileUI then refreshProfileUI() end
end
local function profileDirty()
    return loadedVariant and (not registry.same(values,loadedVariant.savedValues) or loadedVariant.enabled~=loadedVariant.savedEnabled)
end
local function canSave()
    if not loadedVariant or nativeDirty or comparing or previewError or busy or registryBusy or not lastRenderParams or atlasDirty or atlasScheduled then return false end
    if not registry.same(values,lastRenderParams) then return false end
    local _,_,valid=registry.coverage(loadedVariant.base,atlasEntries)
    return valid
end
refreshProfileUI=function()
    local locked=busy or registryBusy
    for index,card in ipairs(cards) do
        local key=profileInfo and profileInfo.profiles[index]
        card.key=key
        if index%2==1 then card.line.Visible=key~=nil end
        card.tile.Visible=key~=nil
        if not key then continue end
        local usage=0
        for _,profile in ipairs(profileInfo and profileInfo.base.databaseProfiles or {}) do
            if profile.rarity==key then usage+=1 end
        end
        card.open.Text=rarityName(key)..(usage>0 and (" · DB "..usage) or "")
        card.open.TextColor3=tierColors[key] or fg
        local item=profileInfo.items[key]
        local current=loadedVariant and loadedVariant.tier==key
        local enabled=if current then loadedVariant.enabled else item and item.enabled
        local exists=item~=nil or current==true
        card.open.BackgroundColor3=if current then rgb(54,75,105) else panel
        card.state.Text=if current and profileDirty() then "Unsaved changes" elseif item then (not item.canEnable and "Review required" or ("Saved r"..item.revision..(item.adjustedSlots==0 and " · neutral" or " · tint"))) elseif current then "New · not saved" elseif profileInfo then "Not configured" else "—"
        card.state.TextColor3=if item and not item.canEnable then rgb(238,179,93) else muted
        card.enabled.Text=if exists then (enabled and "☑ ON" or "☐ OFF") else "—"
        card.enabled.BackgroundColor3=if enabled then rgb(49,104,75) else panel
        card.enabled.Active=not locked and not nativeDirty and exists and (current==true or item.enabled==true or item.canEnable==true)
        card.enabled.AutoButtonColor=card.enabled.Active
        card.open.Active=not locked and profileInfo~=nil
        card.open.AutoButtonColor=card.open.Active
    end
    loadVariant.Text=if profileDirty() then "Discard / reload" else "Refresh / load"
    loadVariant.Active=not locked; loadVariant.AutoButtonColor=not locked
    local base=profileInfo and profileInfo.base
    local lines={}
    local matched,total,valid,observed=0,0,false,{}
    if base then
        matched,total,valid,observed=registry.coverage(base,atlasEntries)
        local slots,expected={},{}
        for slot in pairs(base.sources) do table.insert(slots,slot) end
        table.sort(slots)
        for _,slot in ipairs(slots) do
            local source=base.sources[slot]
            local id=tostring(source.assetId); expected[id]=true
            local state=if lastRenderParams and not atlasDirty and observed[id] then "Previewed" elseif observed[id] then "Loaded" elseif lastRenderParams then "MISSING in preview" else "Source"
            table.insert(lines,slot.." · #"..source.assetId.." · r"..source.revision.." · "..state)
        end
        local extra={}
        for id in pairs(observed) do if not expected[id] then table.insert(extra,id) end end
        table.sort(extra)
        for _,id in ipairs(extra) do table.insert(lines,"EXTRA preview atlas #"..id) end
        if lastRenderParams and not valid then table.insert(lines,"Source mismatch or unregistered atlas. Sync/review before saving.") end
    end
    sourceToggle.Text=(sourceDetails.Visible and "Atlas details ▾" or "Atlas details ▸").." ("..total..")"
    sourceDetails.Text=if #lines>0 then table.concat(lines,"\n") else "No published color atlas slots."
    if registryBusy then
        profileState.Text="Contacting Asset Manager…"
    elseif not loadedVariant then
        profileState.Text=if previewError then "Preview failed: "..previewError elseif busy or atlasDirty or atlasScheduled then "Processing preview (not registered)…" elseif lastRenderParams then "Ad-hoc preview · select a registered profile to save" else "Choose a profile · no recipe loaded."
    else
        local state=if previewError then "Preview failed: "..previewError elseif nativeDirty then "Native overrides active · reset Native tools first" elseif busy or atlasDirty or atlasScheduled then "Processing…" elseif comparing or not lastRenderParams then "Source shown · Preview recipe to save changes" elseif not valid then "Atlas mismatch · "..matched.."/"..total.." slots · save blocked" else "Preview ready · "..matched.."/"..total.." slots"
        local intent=(loadedVariant.enabled and "Processing ON" or "Processing OFF")..(registry.adjusted(values) and " · adjusted" or " · neutral")
        local revision=if loadedVariant.revision>0 then "Saved r"..loadedVariant.revision else "Not saved"
        profileState.Text=rarityName(loadedVariant.tier).." · "..intent.." · "..revision..(profileDirty() and " · UNSAVED" or "")..(loadedVariant.review and " · REVIEW" or "").."\n"..state
    end
    profileState.TextColor3=if previewError then rgb(242,129,119) else fg
    local saveReady=canSave()
    -- An idle profile can recover from source comparison / a failed preview.
    -- Never leave the only save action disabled just because its pixels were released.
    local canRequest=loadedVariant~=nil and not nativeDirty and not locked
        and not atlasDirty and not atlasScheduled and #targets>0
    registerVariant.Active=canRequest; registerVariant.AutoButtonColor=canRequest
    registerVariant.BackgroundColor3=if canRequest then accent else panel
    registerVariant.Text=if registryBusy then "Saving…" elseif busy or atlasDirty or atlasScheduled then "Processing…" elseif saveReady then "Save profile" elseif not loadedVariant then "Select profile" elseif nativeDirty then "Reset native" elseif comparing or not lastRenderParams or previewError then "Preview & save" else "Check atlas"
end
note(pixelPage,"Save profile exports the exact recipe for the next Play after Rojo Sync. OFF retains the recipe. Source comparison does not change it. Runtime bake status is separate.",48)
section(pixelPage,"02  /  True HSV · live atlas preview")
note(pixelPage,"Edit the active profile. Compare with the untouched source using the bottom button. One recipe covers all registered color atlas slots.",42)
slider(pixelPage,"hue","Hue shift (degrees)",-180,180,1,0,false)
slider(pixelPage,"sat","Saturation multiplier",0,2,.05,1,false)
slider(pixelPage,"val","Value multiplier",0,2,.05,1,false)
slider(pixelPage,"bright","Brightness (add)",-1,1,.02,0,false)
slider(pixelPage,"exposure","Exposure (stops)",-3,3,.1,0,false)
slider(pixelPage,"contrast","Contrast multiplier",0,3,.05,1,false)
slider(pixelPage,"gamma","Gamma",.2,3,.05,1,false)
local function foldSection(title,build)
    local header=btn(row(pixelPage,30),title.."  ▸",UDim2.fromScale(0,0),UDim2.fromScale(1,1))
    header.TextXAlignment=Enum.TextXAlignment.Left
    local before={}
    for _,child in ipairs(pixelPage:GetChildren()) do before[child]=true end
    build()
    local content={}
    for _,child in ipairs(pixelPage:GetChildren()) do
        if not before[child] and child:IsA("GuiObject") then child.Visible=false; table.insert(content,child) end
    end
    local open=false
    header.Activated:Connect(function()
        open=not open
        header.Text=title..(open and "  ▾" or "  ▸")
        for _,child in ipairs(content) do child.Visible=open end
    end)
end
foldSection("03  /  RGB and levels",function()
slider(pixelPage,"red","Red multiplier",0,2,.05,1,false)
slider(pixelPage,"green","Green multiplier",0,2,.05,1,false)
slider(pixelPage,"blue","Blue multiplier",0,2,.05,1,false)
slider(pixelPage,"black","Black point",0,.95,.01,0,false)
slider(pixelPage,"white","White point",.05,1,.01,1,false)
slider(pixelPage,"opacity","Alpha multiplier",0,1,.05,1,false)
end)
foldSection("04  /  Effects",function()
choice(pixelPage,"gray","Grayscale",{false,true},false,false)
choice(pixelPage,"sepia","Sepia",{false,true},false,false)
choice(pixelPage,"invert","Invert RGB",{false,true},false,false)
slider(pixelPage,"poster","Posterize (0 = off)",0,32,1,0,false)
slider(pixelPage,"threshold","Threshold (-1 = off)",-1,1,.05,-1,false)
end)
note(pixelPage,"One image per source atlas. RGBA = width × height × 4 bytes, plus engine memory. Image budget: 32 MiB RGBA + two CPU buffers per color atlas. PBR may need asset permissions / Mixed Content beta.",66)
local function resetValues(nativeOnly)
    for k,v in pairs(defaults) do
        if not nativeOnly or not table.find(registry.keys,k) then values[k]=v end
    end
    refresh()
end
local function restoreAll()
    cleanupPixel(); restoreNative(); nativeDirty=false; comparing=false; originalButton.Text="Show source"
end
local function abortIfNeeded()
    if cancelled or unloading then error("Preview cancelled",0) end
end
local function readContent(o,property,legacy)
    local ok,c=pcall(function() return o[property] end)
    if ok and c and c~=Content.none then return c end
    if legacy then
        local good,id=pcall(function() return o[legacy] end)
        if good and type(id)=="string" and id~="" then return Content.fromUri(id) end
    end
    return nil
end
local function contentKey(c)
    local ok,uri=pcall(function() return c.Uri end)
    if ok and uri and uri~="" then return uri end
    local good,obj=pcall(function() return c.Object end)
    if good and obj then return obj end
    return c
end
local pixelTransform = require(script.Parent.StudioTintAtlasProcessor)
local function prepareAtlas()
        local imageCache,auxCache={},{}; local bytes,unique,done,skipped=0,0,0,0
        local function loadImage(content)
            local im=AssetService:CreateEditableImageAsync(content)
            assert(im,"EditableImage allocation failed (memory / asset permissions)")
            if unloading or cancelled then im:Destroy(); abortIfNeeded() end
            table.insert(images,im)
            local amount=im.Size.X*im.Size.Y*4
            assert(bytes+amount<=32*1048576,"32 MiB preview budget exceeded; select fewer meshes")
            bytes=bytes+amount
            return im
        end
        local function createPBR(maps)
            local ok,sa=pcall(function() return AssetService:CreateSurfaceAppearanceAsync(maps) end)
            if ok and sa then return sa end
            -- Older builds may reject mixed URI + EditableImage maps. Preserve maps via a shared editable copy.
            local changed=false
            for k,c in pairs(maps) do
                if k~="ColorMap" then
                    local objOk,obj=pcall(function() return c.Object end)
                    if not (objOk and obj and obj:IsA("EditableImage")) then
                        local key=contentKey(c)
                        local im=auxCache[key]
                        if not im then im=loadImage(c); auxCache[key]=im end
                        maps[k]=Content.fromObject(im); changed=true
                    end
                end
            end
            assert(changed,"CreateSurfaceAppearanceAsync failed: "..tostring(sa))
            abortIfNeeded()
            return AssetService:CreateSurfaceAppearanceAsync(maps)
        end
            for _,r in ipairs(targets) do
                abortIfNeeded()
                local mesh=r.mesh
                if mesh.Parent then
                local sa=mesh:FindFirstChildOfClass("SurfaceAppearance")
                local content=sa and readContent(sa,"ColorMapContent","ColorMap") or nil
                if not content and not sa then content=readContent(mesh,"TextureContent","TextureID") end
                if content then
                local key=contentKey(content)
                local im=imageCache[key]
                if not im then
                    im=loadImage(content)
                    local amount=im.Size.X*im.Size.Y*4
                    local entry={sourceKey=key,im=im,original=im:ReadPixelsBuffer(Vector2.zero,im.Size),scratch=buffer.create(amount)}
                    table.insert(atlasEntries,entry)
                    unique=unique+1; imageCache[key]=im
                end
                local edited=Content.fromObject(im)
                if sa then
                    local maps={ColorMap=edited}
                    for _,map in ipairs({{"NormalMap","NormalMapContent","NormalMap"},{"RoughnessMap","RoughnessMapContent","RoughnessMap"},{"MetalnessMap","MetalnessMapContent","MetalnessMap"},{"EmissiveMask","EmissiveMaskContent"}}) do
                        maps[map[1]]=readContent(sa,map[2],map[3])
                    end
                    local replacement=createPBR(maps)
                    assert(replacement,"SurfaceAppearance creation failed")
                    if unloading or cancelled then replacement:Destroy(); abortIfNeeded() end
                    table.insert(prepared,replacement)
                    replacement.Name=sa.Name
                    replacement.Color=sa.Color; replacement.AlphaMode=sa.AlphaMode
                    replacement.EmissiveStrength=sa.EmissiveStrength; replacement.EmissiveTint=sa.EmissiveTint
                    replacement.ResampleMode=sa.ResampleMode
                    table.insert(pixelChanges,{mesh=mesh,replacement=replacement,original=sa})
                    sa.Parent=nil; replacement.Parent=mesh
                    table.remove(prepared,#prepared)
                else
                    table.insert(pixelChanges,{mesh=mesh,originalContent=mesh.TextureContent})
                    mesh.TextureContent=edited
                end
                done=done+1; report(string.format("Atlas preview: %d/%d | %d unique",done,#targets,unique))
                else skipped=skipped+1 end
                else skipped=skipped+1 end
            end
    atlasStats={done=done,skipped=skipped,unique=unique,bytes=bytes}
end
local function renderPixels()
    if busy or registryBusy or unloading or not widget.Enabled or not pixelPage.Visible then return end
    if #targets==0 then pendingSave=nil; atlasDirty=false; report("Select MeshPart / Model in Explorer"); refreshProfileUI(); return end
    if values.white<=values.black then pendingSave=nil; atlasDirty=false; previewError="White point must be above black point"; report(previewError); refreshProfileUI(); return end
    atlasDirty=false
    if comparing then comparing=false; originalButton.Text="Show source"; if nativeDirty then writeNative() end end
    busy=true; cancelled=false; pending=false; previewError=nil; refreshProfileUI()
    task.spawn(function()
        local start=os.clock()
        local ok,e=pcall(function()
            if not atlasStats then
                report("Loading atlas assets (once)...")
                prepareAtlas()
            end
            abortIfNeeded()
            -- Take the latest parameters after loading. Never transform a previously edited image.
            local p=table.clone(values)
            atlasDirty=false
            assert(p.white>p.black,"White point must be above black point")
            for _,entry in ipairs(atlasEntries) do pixelTransform(entry,p,abortIfNeeded) end
            lastRenderParams = p
            local st=atlasStats
            local cpuBytes=0
            for _,entry in ipairs(atlasEntries) do cpuBytes=cpuBytes+buffer.len(entry.original)+buffer.len(entry.scratch) end
            report(string.format("Live: %d meshes | %d skipped | %d atlases | %.2f MiB images + %.2f MiB buffers | %.2fs",st.done,st.skipped,st.unique,st.bytes/1048576,cpuBytes/1048576,os.clock()-start))
        end)
        busy=false
        if not ok then
            cleanupPixel()
            if not cancelled and not unloading then
                previewError=tostring(e)
                warnError("atlas preview",e)
                report("Atlas preview failed: "..tostring(e).." | see Output")
            end
        end
        if pending or cancelled then
            atlasDirty=false
            restoreAll(); resetValues()
            if widget.Enabled and not unloading then capture(); if refreshSelectionProfiles then refreshSelectionProfiles() end else targets={} end
        end
        pending=false; cancelled=false
        refreshProfileUI()
        if pendingSave then
            local request=pendingSave
            if request.profile~=loadedVariant or request.epoch~=selectionEpoch or not registry.same(values,request.values) then
                pendingSave=nil; registryReport("Save cancelled · recipe or selection changed; save again")
            elseif not ok then
                pendingSave=nil
            elseif canSave() then
                pendingSave=nil; commitProfile()
            elseif not atlasDirty and not atlasScheduled then
                pendingSave=nil; registryReport("Save blocked · atlas coverage mismatch; open Atlas details")
                report("Save blocked · inspect Atlas details")
            end
        end
        if atlasDirty and not unloading then requestAtlasRender() end
    end)
end
requestAtlasRender=function()
    if unloading or not widget.Enabled or not pixelPage.Visible then return end
    if nativeDirty then registryReport("Reset Native tools before editing atlas profiles"); refreshProfileUI(); return end
    atlasDirty=true; previewError=nil; refreshProfileUI()
    if busy or registryBusy or atlasScheduled then return end
    atlasScheduled=true
    -- Coalesce inputs, but don't postpone indefinitely while the slider is moving.
    task.delay(0.03,function()
        atlasScheduled=false
        if atlasDirty and not busy and not unloading and widget.Enabled and pixelPage.Visible then renderPixels() end
    end)
end
local function runRegistry(action)
    if registryBusy or busy or unloading or not widget.Enabled or not pixelPage.Visible then return end
    stopDrag(); registryBusy=true
    local epoch=selectionEpoch
    -- Keep the lock inside the protected operation and always release it,
    -- including an unexpected UI refresh or HTTP failure.
    local ok, err=pcall(function() refreshProfileUI(); action() end)
    registryBusy=false
    if not ok and not unloading and epoch==selectionEpoch then
        registryReport(err); report("Profile operation failed: "..tostring(err)); warnError("profile",err)
    end
    refreshProfileUI()
    if atlasDirty and not unloading then requestAtlasRender() end
    if epoch~=selectionEpoch and refreshSelectionProfiles then refreshSelectionProfiles() end
end
local function showSource()
    pendingSave=nil; atlasDirty=false; previewError=nil; cleanupPixel(); restoreNative()
    comparing=true; originalButton.Text="Preview recipe"
    report("Source shown · no atlas processing in viewport")
    refreshProfileUI()
end
local function loadProfile(key,discard)
    runRegistry(function()
        assert(not nativeDirty,"Reset native changes before loading an atlas profile")
        assert(discard or not profileDirty(),"Unsaved recipe · Save profile or Discard / reload first")
        local epoch=selectionEpoch
        local info=registry.inspect()
        if not key then
            local used={}
            for _,profile in ipairs(info.base.databaseProfiles or {}) do used[profile.rarity]=true end
            key="common"
            for _,candidate in ipairs(info.profiles) do
                if used[candidate] then key=candidate; break end
            end
        end
        assert(epoch==selectionEpoch and widget.Enabled and pixelPage.Visible and not unloading,"Selection changed; load again")
        local ok,snapshot,recipe=pcall(registry.load,key,info)
        if not ok then
            if not loadedVariant then profileInfo=info end
            error(snapshot,0)
        end
        profileInfo=info
        registryReport(info.slug.." · "..info.base.status.." · model #"..info.base.modelAssetId)
        pendingSave=nil; cleanupPixel(); previewError=nil; atlasDirty=false
        tier=key
        for _,k in ipairs(registry.keys) do values[k]=if recipe then recipe[k] else defaults[k] end
        snapshot.savedValues=table.clone(values); snapshot.savedEnabled=snapshot.enabled
        loadedVariant=snapshot
        refresh()
        if recipe and snapshot.enabled then
            comparing=false; originalButton.Text="Show source"; requestAtlasRender()
        else
            showSource()
        end
    end)
end
for _,card in ipairs(cards) do
    card.open.Activated:Connect(function()
        local profileKey=card.key
        if not profileKey or (loadedVariant and loadedVariant.tier==profileKey) then return end
        loadProfile(profileKey,false)
    end)
    card.enabled.Activated:Connect(function()
        local profileKey=card.key
        if not profileKey or registryBusy or busy or nativeDirty or not profileInfo or not widget.Enabled or not pixelPage.Visible then return end
        local item=profileInfo.items[profileKey]
        local current=loadedVariant and loadedVariant.tier==profileKey
        if current and (not item or profileDirty() or (not item.enabled and not item.canEnable)) then
            loadedVariant.enabled=not loadedVariant.enabled
            if not loadedVariant.enabled then showSource() else requestAtlasRender() end
            refreshProfileUI()
            return
        end
        if not item then return end
        runRegistry(function()
            local epoch=selectionEpoch
            if current then assert(item.revision==loadedVariant.revision,"Profile changed; reload first") end
            local saved=registry.setEnabled(item,not item.enabled)
            if epoch~=selectionEpoch or unloading or not widget.Enabled then return end
            profileInfo.items[profileKey]=saved
            if current then
                loadedVariant.enabled=saved.enabled; loadedVariant.savedEnabled=saved.enabled
                loadedVariant.revision=saved.revision
                if saved.enabled then requestAtlasRender() else showSource() end
            end
            registryReport(saved.variantId.." · "..(saved.enabled and "ON" or "OFF").." · saved r"..saved.revision)
        end)
    end)
end
loadVariant.Activated:Connect(function() loadProfile(tier,true) end)
commitProfile=function()
    if not canSave() then return end
    runRegistry(function()
        assert(loadedVariant,"Load profile first")
        assert(not nativeDirty and not comparing,"Use atlas preview without native overrides")
        assert(lastRenderParams and not atlasDirty and not atlasScheduled,"Wait for the current atlas preview to finish")
        local epoch=selectionEpoch
        local saved=registry.save(loadedVariant,values,lastRenderParams,atlasEntries,loadedVariant.enabled)
        if epoch~=selectionEpoch or unloading or not widget.Enabled then return end
        loadedVariant.revision=saved.revision; loadedVariant.review=false
        loadedVariant.savedValues=table.clone(values); loadedVariant.savedEnabled=saved.enabled
        profileInfo.items[loadedVariant.tier]=saved
        local message=saved.variantId.." · saved r"..saved.revision.." · "..tostring(saved.runtimeState or "recipe saved")
        registryReport(message)
        if not saved.enabled then showSource() end
        report(message.." · change any parameter to edit again")
    end)
end
registerVariant.Activated:Connect(function()
    if registryBusy or busy or atlasDirty or atlasScheduled or not loadedVariant or nativeDirty then return end
    if canSave() then commitProfile(); return end
    if comparing or not lastRenderParams or previewError then
        pendingSave={profile=loadedVariant,epoch=selectionEpoch,values=table.clone(values)}
        requestAtlasRender()
    else
        registryReport("Atlas coverage mismatch · open Atlas details; sync source model before saving")
        report("Save blocked · inspect Atlas details")
    end
end)
refreshSelectionProfiles=function()
    local epoch=selectionEpoch
    task.defer(function()
        if epoch~=selectionEpoch or unloading or not widget.Enabled or not pixelPage.Visible or registryBusy or busy then return end
        local ok=pcall(registry.selectedBase)
        if ok then loadProfile(nil,true) else refreshProfileUI() end
    end)
end
nativeTab.Activated:Connect(function()
    if busy or registryBusy then return end
    stopDrag(); pendingSave=nil; atlasDirty=false; cleanupPixel(); comparing=false
    nativePage.Visible=true; pixelPage.Visible=false; nativeTab.BackgroundColor3=accent; pixelTab.BackgroundColor3=panel
    applyButton.Visible=true; registerVariant.Visible=false
    originalButton.Text="Show source"; resetButton.Text="Reset"
end)
pixelTab.Activated:Connect(function()
    if busy or registryBusy then return end
    stopDrag(); nativePage.Visible=false; pixelPage.Visible=true; nativeTab.BackgroundColor3=panel; pixelTab.BackgroundColor3=accent
    applyButton.Visible=false; registerVariant.Visible=true; resetButton.Text="Reset recipe"
    if nativeDirty then
        registryReport("Native overrides active · reset Native tools before editing atlas profiles")
    elseif loadedVariant then
        if loadedVariant.enabled then requestAtlasRender() else showSource() end
    else
        refreshSelectionProfiles()
    end
    refreshProfileUI()
end)
originalButton.Activated:Connect(function()
    if busy or registryBusy then return end
    if pixelPage.Visible then
        if nativeDirty then registryReport("Reset Native tools first"); return end
        if comparing or not lastRenderParams then requestAtlasRender() else showSource() end
        return
    end
    atlasDirty=false; cleanupPixel()
    if comparing then
        comparing=false; originalButton.Text="Show source"
        if nativeDirty then writeNative() else report(summary()) end
    else
        restoreNative(); comparing=true; originalButton.Text="Show preview"; report("Showing source. Change a value or click Show preview.")
    end
end)
resetButton.Activated:Connect(function()
    if registryBusy then return end
    stopDrag(); pendingSave=nil
    if pixelPage.Visible then
        if nativeDirty then registryReport("Reset Native tools first"); return end
        for _,k in ipairs(registry.keys) do values[k]=defaults[k] end
        refresh(); requestAtlasRender()
        return
    end
    atlasDirty=false
    if busy then cancelled=true; pending=true; report("Cancelling preview..."); return end
    restoreAll(); resetValues(true); capture(); refreshProfileUI()
end)
applyButton.Activated:Connect(function()
    if pixelPage.Visible then return end
    if busy or registryBusy or #targets==0 then return end
    if RunService:IsRunning() then report("Apply native is disabled in Play mode; preview only"); return end
    if #pixelChanges>0 then report("Pixel preview is temporary. Reset pixel preview before applying native."); return end
    if not nativeDirty then report("No native overrides to apply"); return end
    restoreNative()
    local recording=History:TryBeginRecording("MonsterTintLabV4","Apply native monster appearance")
    if not recording then report("Cannot begin undo recording"); return end
    local ok,result=pcall(writeNative)
    if not ok or not result then
        restoreNative(); History:FinishRecording(recording,Enum.FinishRecordingOperation.Cancel)
        report("Apply failed, changes reverted; see Output"); return
    end
    History:FinishRecording(recording,Enum.FinishRecordingOperation.Commit)
    journal={}; created={}; nativeDirty=false; comparing=false; originalButton.Text="Show source"
    resetValues(true); capture(); report("Native applied | Ctrl+Z to undo | "..summary())
end)
local function changeSelection()
    selectionEpoch += 1
    clearVariant()
    stopDrag(); atlasDirty=false
    if busy then cancelled=true; pending=true; report("Cancelling atlas preview..."); return end
    restoreAll(); resetValues(); if widget.Enabled then capture(); refreshSelectionProfiles() else targets={} end
end
Selection.SelectionChanged:Connect(function() if widget.Enabled then changeSelection() end end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function() toggle:SetActive(widget.Enabled); changeSelection() end)
toggle.Click:Connect(function() widget.Enabled=not widget.Enabled end)
plugin.Unloading:Connect(function() unloading=true; cancelled=true; atlasDirty=false; stopDrag(); restoreAll() end)
if widget.Enabled then capture() end
clearVariant()
refresh()
if widget.Enabled then refreshSelectionProfiles() end
end
