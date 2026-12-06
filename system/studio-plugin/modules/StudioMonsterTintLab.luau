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
widget.Title = "Monster Tint Lab v4"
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
local nativeTab=btn(tabbar,"Native / cheap",UDim2.fromScale(0,0),UDim2.new(.5,-3,1,0),accent)
local pixelTab=btn(tabbar,"Atlas / true HSV",UDim2.new(.5,3,0,0),UDim2.new(.5,-3,1,0))
local function page()
    local o=new("ScrollingFrame",root,{Position=UDim2.fromOffset(8,88),Size=UDim2.new(1,-16,1,-144),BackgroundTransparency=1,BorderSizePixel=0,CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollBarThickness=6})
    new("UIListLayout",o,{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,5)})
    new("UIPadding",o,{PaddingRight=UDim.new(0,9),PaddingBottom=UDim.new(0,10)})
    return o
end
local nativePage,pixelPage=page(),page(); pixelPage.Visible=false
local footer=new("Frame",root,{Position=UDim2.new(0,8,1,-49),Size=UDim2.new(1,-16,0,40),BackgroundTransparency=1})
local originalButton=btn(footer,"Original",UDim2.fromScale(0,0),UDim2.new(1/3,-4,1,0))
local resetButton=btn(footer,"Reset",UDim2.new(1/3,2,0,0),UDim2.new(1/3,-4,1,0))
local applyButton=btn(footer,"Apply native",UDim2.new(2/3,4,0,0),UDim2.new(1/3,-4,1,0),accent)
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
local loadedVariant
local requestAtlasRender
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
local function report(text) status.Text=text end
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
    if busy or unloading then return end
    atlasDirty=false
    cleanupPixel()
    if rebuild or comparing then restoreNative() end
    comparing=false; originalButton.Text="Original"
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
        if busy then box.Text=values[key]; return end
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
        if busy and isNative then return end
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
        if busy and isNative then return end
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
    if busy then return end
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
section(pixelPage,"00  /  Monster evolution")
local registryStatus = note(pixelPage,"Select a complete registered monster model in Edit Mode.",44)
local tierRow = row(pixelPage,30)
local tierButton = btn(tierRow,"Rare",UDim2.fromScale(0,0),UDim2.new(.32,-3,1,0))
local loadVariant = btn(tierRow,"Load variant",UDim2.new(.32,3,0,0),UDim2.new(.68,-3,1,0))
local registerVariant = btn(row(pixelPage,32),"Register / Save draft",UDim2.fromScale(0,0),UDim2.fromScale(1,1),accent)
local tiers = {"hard","rare","mystic","immortal","hero"}
local tier = "rare"
local function registryReport(message) registryStatus.Text = tostring(message) end
local function clearVariant()
    loadedVariant = nil
    local ok, slug = pcall(registry.selectedBase)
    registryReport(if ok then slug .. " · " .. tier .. " · Load variant" else tostring(slug))
end
section(pixelPage,"01  /  Actual atlas pixel processing")
note(pixelPage,"True Hue Shift, not tint. Live preview while changing values. No Render button. Preview only; original asset is never overwritten.",48)
slider(pixelPage,"hue","Hue shift (degrees)",-180,180,1,0,false)
slider(pixelPage,"sat","Saturation multiplier",0,2,.05,1,false)
slider(pixelPage,"val","Value multiplier",0,2,.05,1,false)
slider(pixelPage,"bright","Brightness (add)",-1,1,.02,0,false)
slider(pixelPage,"exposure","Exposure (stops)",-3,3,.1,0,false)
slider(pixelPage,"contrast","Contrast multiplier",0,3,.05,1,false)
slider(pixelPage,"gamma","Gamma",.2,3,.05,1,false)
section(pixelPage,"02  /  RGB and levels")
slider(pixelPage,"red","Red multiplier",0,2,.05,1,false)
slider(pixelPage,"green","Green multiplier",0,2,.05,1,false)
slider(pixelPage,"blue","Blue multiplier",0,2,.05,1,false)
slider(pixelPage,"black","Black point",0,.95,.01,0,false)
slider(pixelPage,"white","White point",.05,1,.01,1,false)
slider(pixelPage,"opacity","Alpha multiplier",0,1,.05,1,false)
section(pixelPage,"03  /  Effects")
choice(pixelPage,"gray","Grayscale",{false,true},false,false)
choice(pixelPage,"sepia","Sepia",{false,true},false,false)
choice(pixelPage,"invert","Invert RGB",{false,true},false,false)
slider(pixelPage,"poster","Posterize (0 = off)",0,32,1,0,false)
slider(pixelPage,"threshold","Threshold (-1 = off)",-1,1,.05,-1,false)
local pixelReset=btn(row(pixelPage,30),"Reset pixel parameters",UDim2.fromScale(0,0),UDim2.fromScale(1,1))
note(pixelPage,"One image per source atlas. RGBA = width × height × 4 bytes, plus engine memory. Image budget: 32 MiB RGBA + two CPU buffers per color atlas. PBR may need asset permissions / Mixed Content beta.",66)
local function resetValues()
    for k,v in pairs(defaults) do values[k]=v end
    refresh()
end
local function restoreAll()
    cleanupPixel(); restoreNative(); nativeDirty=false; comparing=false; originalButton.Text="Original"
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
    if busy or unloading or not widget.Enabled or not pixelPage.Visible then return end
    if #targets==0 then atlasDirty=false; report("Select MeshPart / Model in Explorer"); return end
    if values.white<=values.black then report("White point must be above black point"); return end
    atlasDirty=false
    if comparing then comparing=false; originalButton.Text="Original"; if nativeDirty then writeNative() end end
    busy=true; cancelled=false; pending=false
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
            if p.white<=p.black then report("White point must be above black point"); return end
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
                warnError("atlas preview",e)
                report("Atlas preview failed: "..tostring(e).." | see Output")
            end
        end
        if pending or cancelled then
            atlasDirty=false
            restoreAll(); resetValues()
            if widget.Enabled and not unloading then capture() else targets={} end
        end
        pending=false; cancelled=false
        if atlasDirty and not unloading then requestAtlasRender() end
    end)
end
requestAtlasRender=function()
    if unloading or not widget.Enabled or not pixelPage.Visible then return end
    atlasDirty=true
    if busy or atlasScheduled then return end
    atlasScheduled=true
    -- Coalesce inputs, but don't postpone indefinitely while the slider is moving.
    task.delay(0.03,function()
        atlasScheduled=false
        if atlasDirty and not busy and not unloading and widget.Enabled and pixelPage.Visible then renderPixels() end
    end)
end
local function runRegistry(action)
    if registryBusy or busy or unloading or not widget.Enabled or not pixelPage.Visible then return end
    registryBusy = true
    local ok, err = pcall(action)
    registryBusy = false
    if not ok and not unloading then registryReport(err) end
end
tierButton.Activated:Connect(function()
    if registryBusy or busy then return end
    tier = tiers[(table.find(tiers,tier) or 1)%#tiers+1]
    tierButton.Text = tier:sub(1,1):upper() .. tier:sub(2)
    clearVariant()
end)
loadVariant.Activated:Connect(function()
    runRegistry(function()
        assert(not nativeDirty,"Reset native changes before registering an atlas")
        local epoch = selectionEpoch
        local snapshot, recipe = registry.load(tier)
        assert(epoch == selectionEpoch and widget.Enabled and pixelPage.Visible and not unloading,"Selection changed; load again")
        assert(not busy and not nativeDirty,"Preview changed during load; wait or reset and load again")
        cleanupPixel()
        comparing=false; originalButton.Text="Original"
        for _,k in ipairs(registry.keys) do values[k] = if recipe then recipe[k] else defaults[k] end
        loadedVariant = snapshot
        refresh()
        registryReport(snapshot.slug .. " · " .. tier .. (if snapshot.revision > 0 then " · existing draft" else " · new draft"))
        requestAtlasRender()
    end)
end)
registerVariant.Activated:Connect(function()
    runRegistry(function()
        assert(loadedVariant,"Load variant first")
        assert(not nativeDirty and not comparing,"Use atlas preview without native overrides")
        assert(lastRenderParams and not atlasDirty and not atlasScheduled,"Wait for the current atlas preview to finish")
        local epoch = selectionEpoch
        local saved = registry.save(loadedVariant,values,lastRenderParams,atlasEntries)
        if epoch ~= selectionEpoch or unloading or not widget.Enabled then return end
        loadedVariant.revision = saved.revision
        registryReport(saved.variantId .. " · DRAFT r" .. tostring(saved.revision) .. " · no publication")
    end)
end)
pixelReset.Activated:Connect(function()
    for _,k in ipairs({"hue","sat","val","bright","exposure","contrast","gamma","red","green","blue","black","white","opacity","gray","sepia","invert","poster","threshold"}) do values[k]=defaults[k] end
    refresh(); requestAtlasRender()
end)
nativeTab.Activated:Connect(function()
    stopDrag(); nativePage.Visible=true; pixelPage.Visible=false; nativeTab.BackgroundColor3=accent; pixelTab.BackgroundColor3=panel; applyButton.Text="Apply native"; applyButton.Visible=true
    originalButton.Size=UDim2.new(1/3,-4,1,0); resetButton.Position=UDim2.new(1/3,2,0,0); resetButton.Size=UDim2.new(1/3,-4,1,0)
end)
pixelTab.Activated:Connect(function()
    stopDrag(); nativePage.Visible=false; pixelPage.Visible=true; nativeTab.BackgroundColor3=panel; pixelTab.BackgroundColor3=accent; applyButton.Visible=false
    originalButton.Size=UDim2.new(.5,-3,1,0); resetButton.Position=UDim2.new(.5,3,0,0); resetButton.Size=UDim2.new(.5,-3,1,0)
    if atlasDirty and not comparing then requestAtlasRender() end
end)
originalButton.Activated:Connect(function()
    if busy then return end
    atlasDirty=false; cleanupPixel()
    if comparing then
        comparing=false; originalButton.Text="Original"
        if nativeDirty then writeNative() else report(summary()) end
        if pixelPage.Visible then requestAtlasRender() end
    else
        restoreNative(); comparing=true; originalButton.Text="Show preview"; report("Showing original. Change a value or click Show preview.")
    end
end)
resetButton.Activated:Connect(function()
    stopDrag(); atlasDirty=false
    if busy then cancelled=true; pending=true; report("Cancelling preview..."); return end
    restoreAll(); resetValues(); capture()
end)
applyButton.Activated:Connect(function()
    if pixelPage.Visible then return end
    if busy or #targets==0 then return end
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
    journal={}; created={}; nativeDirty=false; comparing=false; originalButton.Text="Original"
    resetValues(); capture(); report("Native applied | Ctrl+Z to undo | "..summary())
end)
local function changeSelection()
    selectionEpoch += 1
    clearVariant()
    stopDrag(); atlasDirty=false
    if busy then cancelled=true; pending=true; report("Cancelling atlas preview..."); return end
    restoreAll(); resetValues(); if widget.Enabled then capture() else targets={} end
end
Selection.SelectionChanged:Connect(function() if widget.Enabled then changeSelection() end end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function() toggle:SetActive(widget.Enabled); changeSelection() end)
toggle.Click:Connect(function() widget.Enabled=not widget.Enabled end)
plugin.Unloading:Connect(function() unloading=true; cancelled=true; atlasDirty=false; stopDrag(); restoreAll() end)
if widget.Enabled then capture() end
clearVariant()
refresh()
end
