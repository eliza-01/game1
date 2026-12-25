-- Studio-only local weapon-effect tuning. Does not publish or edit a model.
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local HttpService=game:GetService("HttpService")
local Debug={}
local BG=Color3.fromRGB(23,29,38)
local TILE=Color3.fromRGB(44,55,68)
local GOLD=Color3.fromRGB(239,217,164)
local INK=Color3.fromRGB(235,240,244)

local function make(parent,kind,props)
    local item=Instance.new(kind)
    for k,v in pairs(props)do item[k]=v end
    item.Parent=parent;return item
end
local function round(gui)
    make(gui,"UICorner",{CornerRadius=UDim.new(0,5)})
end
local function button(parent,text,width,height)
    local b=make(parent,"TextButton",{Text=text,Size=UDim2.fromOffset(width,height),Font=Enum.Font.GothamBold,
        TextSize=12,TextColor3=INK,BackgroundColor3=TILE,BorderSizePixel=0})
    round(b);return b
end
local function label(parent,text,width,height)
    return make(parent,"TextLabel",{Text=text,Size=UDim2.fromOffset(width,height),BackgroundTransparency=1,
        Font=Enum.Font.GothamMedium,TextSize=12,TextColor3=GOLD,TextXAlignment=Enum.TextXAlignment.Left})
end

function Debug.Start(Preview, initialSettings, initiallyOpen, ColorWheel, initialTab, initialDrafts, PresetPanel, initialCatalog, initialPresetState)
    if not RunService:IsStudio() then return end
    ColorWheel=ColorWheel or require(script.Parent:WaitForChild("WeaponFxColorWheel"))
    PresetPanel=PresetPanel or require(script.Parent:WaitForChild("WeaponFxPresetPanel"))
    local player=Players.LocalPlayer
    local playerGui=player:WaitForChild("PlayerGui")
    local shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    local profile=require(shared:WaitForChild("world"):WaitForChild("BlockFireProfile"))
    local fireTexture=profile.texture(workspace:GetAttribute(profile.textureKey)) or profile.defaultTexture
    if playerGui:FindFirstChild("Game1WeaponFxDebug") then return end
    local wallet=playerGui:WaitForChild("Game1Wallet",15)
    local gold=wallet and wallet:WaitForChild("Gold",10)
    local coin=gold and gold:WaitForChild("Coin",10)
    if not coin then return end
    local gui=make(playerGui,"ScreenGui",{Name="Game1WeaponFxDebug",ResetOnSpawn=false,
        ScreenInsets=Enum.ScreenInsets.DeviceSafeInsets,DisplayOrder=90})
    local toggle=button(gui,"FX Debug",66,27)
    toggle.Name="WeaponFxToggle"
    local panel=make(gui,"Frame",{Name="WeaponFxPanel",BackgroundColor3=BG,BorderSizePixel=0,Visible=initiallyOpen==true,Active=true})
    round(panel);make(panel,"UIStroke",{Color=Color3.fromRGB(107,117,129),Thickness=1})
    local title=label(panel,"WEAPON FX · LIVE PREVIEW",220,28);title.Position=UDim2.fromOffset(8,0)
    local close=button(panel,"×",28,26);close.AnchorPoint=Vector2.new(1,0);close.Position=UDim2.new(1,-4,0,3)
    local scroll=make(panel,"ScrollingFrame",{Name="Settings",Position=UDim2.fromOffset(7,32),Size=UDim2.new(1,-14,1,-39),
        BackgroundTransparency=1,BorderSizePixel=0,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollBarThickness=4})
    make(scroll,"UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,3)})
    local settings=Preview.Normalize(initialSettings)
    local drafts=Preview.NewStyleDrafts(settings,initialDrafts)
    -- Attribute-backed session drafts are readable for live debug reloads.
    -- No runtime persistence or server remotes for Studio-only tuning.
    local draftFolder=make(gui,"Folder",{Name="StyleDrafts"})
    local draftNodes={}
    local function draftValue(key,value)return if key=="flamePalette" then HttpService:JSONEncode(value) else value end
    for _,style in ipairs(Preview.Styles)do
        local node=make(draftFolder,"Folder",{Name=style})
        draftNodes[style]=node
        for _,key in ipairs(Preview.FlameKeys)do node:SetAttribute(key,draftValue(key,drafts[style][key])) end
    end
    local order=0
    local activeTab=if initialTab=="glow" or initialTab=="spiral" then initialTab else "flame"
    local groups={flame={},glow={},spiral={}}
    local function row(height,group)
        order+=1
        local result=make(scroll,"Frame",{Size=UDim2.new(1,-4,0,height),BackgroundTransparency=1,LayoutOrder=order})
        if group then
            result:SetAttribute("FxSection",group)
            result.Visible=group==activeTab
            table.insert(groups[group],result)
        end
        return result
    end
    local tabs=row(30)
    local flameTab=button(tabs,"Flame",87,29);flameTab.Name="FlameTab"
    local glowTab=button(tabs,"Glow",87,29);glowTab.Name="GlowTab";glowTab.Position=UDim2.fromOffset(90,0)
    local spiralTab=button(tabs,"Spiral",87,29);spiralTab.Name="SpiralTab";spiralTab.Position=UDim2.fromOffset(180,0)
    local status=label(row(23),"",267,23)
    local presetRow=row(25);presetRow.Name="EnchantPresets"
    local flameButton=button(row(28,"flame"),"Flame",267,27)
    local glowButton=button(row(28,"glow"),"Glow",267,27)
    local spiralButton=button(row(28,"spiral"),"Spiral",267,27);spiralButton.Name="SpiralEnabled"
    local spiralAutoButton=button(row(28,"spiral"),"Match flame color",267,27);spiralAutoButton.Name="SpiralColorAuto"
    local spiralHint=label(row(32,"spiral"),"Start and length match Flame; bow halves share count.",267,32)
    spiralHint.TextSize=11;spiralHint.TextWrapped=true
    local mode=button(row(28,"flame"),"Flame style",267,27);mode.Name="FlameStyle"
    local inputs={}
    local paletteIndex=1
    local syncPalette
    local function selectedFlameColor()
        paletteIndex=math.clamp(paletteIndex,1,#settings.flamePalette)
        return Color3.fromHex(settings.flamePalette[paletteIndex]:sub(2))
    end
    local function setPaletteColor(color)
        local colors=table.clone(settings.flamePalette)
        colors[paletteIndex]="#"..color:ToHex():lower()
        settings.flamePalette=colors;settings.flameColor=Color3.fromHex(colors[1]:sub(2))
    end
    local blinkToggle,lightToggle,lightAutoButton
    local speedAutoButton=button(row(28,"flame"),"Particle speed: Auto",267,27)
    speedAutoButton.Name="ParticleSpeedAuto"
    local wheel
    local current,actor,weapon
    local actorLinks={}
    local modelLinks={}
    local links={}
    local disposed=false
    local pending=false
    local function clear()
        if current then current.Destroy();current=nil end
        weapon=nil
    end
    local function apply()
        Preview.RememberStyle(drafts,settings)
        local node=draftNodes[settings.flameStyle]
        for _,key in ipairs(Preview.FlameKeys)do
            local value=draftValue(key,settings[key])
            if node:GetAttribute(key)~=value then node:SetAttribute(key,value) end
        end
        if current then current.Apply(settings) end
        glowButton.Text=if settings.glow then "Glow ON" else "Glow OFF"
        spiralButton.Text=if settings.spiral then "Spiral ON" else "Spiral OFF"
        spiralButton.BackgroundColor3=if settings.spiral then Color3.fromRGB(51,88,103) else TILE
        spiralAutoButton.Text=if settings.spiralColorAuto then "Match flame color: ON" else "Match flame color: OFF"
        spiralAutoButton.BackgroundColor3=if settings.spiralColorAuto then Color3.fromRGB(51,88,103) else TILE
        speedAutoButton.Text=if settings.particleSpeedAuto then "Particle speed: Auto" else "Particle speed: Manual"
        speedAutoButton.BackgroundColor3=if settings.particleSpeedAuto then Color3.fromRGB(51,88,103) else TILE
        if blinkToggle then
            local forced=settings.flameColorMode=="queue" and Preview.SupportsColorMode(settings.flameStyle)
            local enabled=forced or settings.flameBlink
            blinkToggle.Text=if enabled then utf8.char(0x2713) else ""
            blinkToggle.BackgroundColor3=if enabled then Color3.fromRGB(51,88,103) else TILE
            blinkToggle.Active=not forced;blinkToggle.Interactable=not forced
        end
        if lightToggle then
            lightToggle.Text=if settings.light then "Light ON" else "Light OFF"
            lightToggle.BackgroundColor3=if settings.light then Color3.fromRGB(51,88,103) else TILE
            lightAutoButton.Text=if settings.lightColorAuto then "Auto color: #"..Preview.LightColor(settings):ToHex() else "Manual color"
            lightAutoButton.BackgroundColor3=if settings.lightColorAuto then Color3.fromRGB(51,88,103) else TILE
        end
        flameButton.Text=if settings.flame then "Flame ON" else "Flame OFF"
        mode.Text=if settings.flameStyle=="ribbon" then "Style: Ribbon (low cost)" elseif settings.flameStyle=="particle" then "Style: Fire particles" elseif settings.flameStyle=="lineage" then "Style: Lineage (8 sprites)" else "Style: Flow (original)"
        glowButton.BackgroundColor3=if settings.glow then Color3.fromRGB(51,88,103) else TILE
        flameButton.BackgroundColor3=if settings.flame then Color3.fromRGB(43,75,129) else TILE
        status.Text=if current then string.format(if current.Bidirectional then "Bow · total span %.2f studs" else "Blade · pivot to tip %.2f studs",current.Length) else "Equip a weapon"
        flameTab.BackgroundColor3=if activeTab=="flame" then Color3.fromRGB(66,86,120) else TILE
        glowTab.BackgroundColor3=if activeTab=="glow" then Color3.fromRGB(66,86,120) else TILE
        spiralTab.BackgroundColor3=if activeTab=="spiral" then Color3.fromRGB(66,86,120) else TILE
        spiralTab.Text=if settings.spiral then "Spiral ON" else "Spiral"
        flameTab.Text=if settings.flame then "Flame •" else "Flame"
        glowTab.Text=if settings.glow then "Glow •" else "Glow"
        tabs:SetAttribute("ActiveTab",activeTab)
        if syncPalette then syncPalette() end
    end
    local function refreshWeapon()
        local nextWeapon
        if panel.Visible and actor and actor.Parent and actor:GetAttribute("LifeState")=="Alive" then
            for _,child in ipairs(actor:GetChildren())do
                if child:IsA("Model") and child:GetAttribute("Game1WeaponAttachment")==true
                    and child.Name=="EquippedWeapon" and child:GetAttribute("WeaponType")~="fishing_rod" then
                    nextWeapon=child;break
                end
            end
        end
        if nextWeapon~=weapon or (current and not current.IsValid()) then
            clear();weapon=nextWeapon
        end
        -- Replication may deliver the Model before its grip/mesh.
        -- Retry only on relevant readiness changes, not every frame.
        if weapon and not current then current=Preview.Create(weapon,fireTexture) end
        apply()
    end
    local function scheduleRefresh()
        if pending or disposed then return end
        pending=true
        task.defer(function()
            pending=false
            if not disposed then refreshWeapon() end
        end)
    end
    local function unwatchModel(model)
        local connections=modelLinks[model]
        if connections then for _,link in ipairs(connections)do link:Disconnect()end end
        modelLinks[model]=nil
    end
    local function watchModel(model)
        if not model:IsA("Model") or modelLinks[model] then return end
        local connections={}
        modelLinks[model]=connections
        for _,key in {"Game1WeaponAttachment","WeaponSlug","WeaponType"}do
            table.insert(connections,model:GetAttributeChangedSignal(key):Connect(scheduleRefresh))
        end
        local function readiness(child)
            if (model==weapon or model.Name=="EquippedWeapon" or model:GetAttribute("Game1WeaponAttachment")==true)
                and (child.Name=="Game1WeaponGrip" or child:IsA("BasePart")) then scheduleRefresh() end
        end
        table.insert(connections,model.DescendantAdded:Connect(readiness))
        table.insert(connections,model.DescendantRemoving:Connect(readiness))
    end
    local function clearModelLinks()
        for model in pairs(modelLinks)do unwatchModel(model) end
    end
    local function bindActor(character)
        clear()
        for _,link in ipairs(actorLinks)do link:Disconnect()end;table.clear(actorLinks)
        clearModelLinks()
        actor=character
        if actor then
            table.insert(actorLinks,actor.ChildAdded:Connect(function(child)watchModel(child);scheduleRefresh()end))
            table.insert(actorLinks,actor.ChildRemoved:Connect(function(child)unwatchModel(child);scheduleRefresh()end))
            table.insert(actorLinks,actor:GetAttributeChangedSignal("LifeState"):Connect(scheduleRefresh))
            table.insert(actorLinks,actor:GetAttributeChangedSignal("EquippedWeaponSlug"):Connect(scheduleRefresh))
            for _,child in actor:GetChildren()do watchModel(child) end
        end
        refreshWeapon()
    end
    local function syncFields()
        for key,input in pairs(inputs)do
            local value=if key=="flameColor" then selectedFlameColor() else settings[key]
            input.Text=if typeof(value)=="Color3" then "#" .. value:ToHex() else string.format("%.3g",value)
        end
        if wheel then wheel.SetColor(if activeTab=="flame" then selectedFlameColor() elseif activeTab=="spiral" and settings.spiralColorAuto then settings.flameColor else settings[activeTab.."Color"]) end
    end
    for _,entry in {{"flameColor","Flame color · HEX","flame"},{"glowColor","Glow color · HEX","glow"},{"spiralColor","Spiral color · HEX","spiral"}}do
        local key,caption,group=table.unpack(entry)
        local line=row(27,group);label(line,caption,160,27)
        local input=make(line,"TextBox",{Position=UDim2.fromOffset(162,0),Size=UDim2.fromOffset(105,26),
            TextColor3=INK,BackgroundColor3=TILE,BorderSizePixel=0,TextSize=12,Font=Enum.Font.Gotham,
            ClearTextOnFocus=false})
        input.Name=key;round(input);inputs[key]=input
        input.FocusLost:Connect(function()
            local hex=input.Text:match("^#?([%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F])$")
            if hex then if key=="flameColor" then setPaletteColor(Color3.fromHex(hex)) else settings[key]=Color3.fromHex(hex);if key=="spiralColor" then settings.spiralColorAuto=false end end end
            syncFields();apply()
        end)
    end
    local wheelRow=row(134)
    wheelRow.Name="FxColorWheel"
    wheel=ColorWheel.Create(wheelRow,function(color)
        local key=activeTab.."Color"
        if activeTab=="flame" then setPaletteColor(color) else settings[key]=color;if activeTab=="spiral" then settings.spiralColorAuto=false end end
        inputs[key].Text="#"..color:ToHex()
        apply()
    end,function(dragging)scroll.ScrollingEnabled=not dragging end)
    if not wheel.Available then wheelRow.Visible=false end
    local paletteRow=row(27,"flame");paletteRow.Name="FlamePalette"
    local swatches,strokes={},{}
    for i=1,Preview.MaxPaletteColors do
        local swatch=button(paletteRow,tostring(i),30,26);swatch.Name="FlameColor"..i;swatch.Position=UDim2.fromOffset((i-1)*32,0)
        local outline=make(swatch,"UIStroke",{Color=GOLD,Thickness=2,Enabled=false})
        swatches[i]=swatch;strokes[i]=outline
        swatch.Activated:Connect(function()if i<=#settings.flamePalette then paletteIndex=i;syncFields();apply() end end)
    end
    local addColor=button(paletteRow,"+",34,26);addColor.Name="FlamePaletteAdd";addColor.Position=UDim2.fromOffset(195,0)
    local removeColor=button(paletteRow,"-",34,26);removeColor.Name="FlamePaletteRemove";removeColor.Position=UDim2.fromOffset(233,0)
    addColor.Activated:Connect(function()
        if #settings.flamePalette>=Preview.MaxPaletteColors then return end
        local colors=table.clone(settings.flamePalette);table.insert(colors,colors[paletteIndex]);settings.flamePalette=colors;paletteIndex=#colors;syncFields();apply()
    end)
    removeColor.Activated:Connect(function()
        if #settings.flamePalette<=1 then return end
        local colors=table.clone(settings.flamePalette);table.remove(colors,paletteIndex);settings.flamePalette=colors;settings.flameColor=Color3.fromHex(colors[1]:sub(2));paletteIndex=math.min(paletteIndex,#colors);syncFields();apply()
    end)
    local colorModesRow=row(27,"flame");colorModesRow.Name="FlameColorModes"
    local colorModeButtons={}
    for i,key in ipairs(Preview.ColorModes)do
        local control=button(colorModesRow,key:sub(1,1):upper()..key:sub(2),65,26);control.Name="FlameColorMode"..key;control.Position=UDim2.fromOffset((i-1)*67,0)
        colorModeButtons[key]=control
        control.Activated:Connect(function()if key=="basic" or Preview.SupportsColorMode(settings.flameStyle) then settings.flameColorMode=key;apply()end end)
    end
    local colorModeHint=label(row(18,"flame"),"",267,18);colorModeHint.TextSize=10
    syncPalette=function()
        selectedFlameColor()
        local colors=settings.flamePalette
        for i,swatch in ipairs(swatches)do
            swatch.Visible=i<=#colors
            if colors[i] then swatch.BackgroundColor3=Color3.fromHex(colors[i]:sub(2));strokes[i].Enabled=i==paletteIndex end
        end
        addColor.Active=#colors<Preview.MaxPaletteColors;addColor.Interactable=addColor.Active
        removeColor.Active=#colors>1;removeColor.Interactable=removeColor.Active
        local supported=Preview.SupportsColorMode(settings.flameStyle)
        for key,control in pairs(colorModeButtons)do
            local enabled=supported or key=="basic"
            control.Active=enabled;control.Interactable=enabled
            control.BackgroundColor3=if key==(if supported then settings.flameColorMode else "basic") and enabled then Color3.fromRGB(51,88,103) else TILE
            control.TextTransparency=if enabled then 0 else .5
        end
        colorModeHint.Text=if not supported then "Flow / Ribbon: Basic only" elseif settings.flameColorMode=="queue" then "Queue: Blink is automatic" elseif settings.flameColorMode=="replace" then "Replace: speed uses Blink Hz" else "Select a swatch, then edit its color"
    end
    local function switchTab(tab)
        if activeTab==tab then return end
        wheel.Release()
        activeTab=tab
        for group,rows in pairs(groups)do for _,item in ipairs(rows)do item.Visible=group==tab end end
        scroll.CanvasPosition=Vector2.zero
        syncFields();apply()
    end
    flameTab.Activated:Connect(function()switchTab("flame")end)
    glowTab.Activated:Connect(function()switchTab("glow")end)
    spiralTab.Activated:Connect(function()switchTab("spiral")end)
    local reset
    local groupLabel=label(row(20),"PLACEMENT & EFFECT",267,20)
    groupLabel.TextColor3=Color3.fromRGB(147,170,194)
    for _,field in ipairs(Preview.Fields)do
        local key,title,lo,hi,step=table.unpack(field)
        local group=if key:sub(1,5)=="light" or key:sub(1,8)=="rotation" then nil elseif key:sub(1,4)=="glow" then "glow" elseif key:sub(1,6)=="spiral" then "spiral" else "flame"
        if key=="rotationX" then
            local heading=label(row(22),"PIVOT ROTATION · DEGREES",267,22)
            heading.TextColor3=Color3.fromRGB(147,170,194)
        end
        if key=="lightBrightness" then
            reset=button(row(29),"Reset current section",267,28)
            reset.Activated:Connect(function()settings=Preview.ResetSection(drafts,settings,activeTab);syncFields();apply()end)
            local heading=label(row(22),"WORLD LIGHT · PREVIEW",267,22)
            heading.TextColor3=Color3.fromRGB(147,170,194)
            lightToggle=button(row(28),"Light ON",267,27);lightToggle.Name="LightEnabled"
            lightToggle.Activated:Connect(function()settings.light=not settings.light;apply()end)
            lightAutoButton=button(row(28),"Auto color",267,27);lightAutoButton.Name="LightColorAuto"
            lightAutoButton.Activated:Connect(function()settings.lightColorAuto=not settings.lightColorAuto;apply()end)
            local colorRow=row(27);label(colorRow,"Manual color · HEX",160,27)
            local color=make(colorRow,"TextBox",{Name="lightColor",Position=UDim2.fromOffset(162,0),Size=UDim2.fromOffset(105,26),
                TextColor3=INK,BackgroundColor3=TILE,BorderSizePixel=0,TextSize=12,Font=Enum.Font.Gotham,ClearTextOnFocus=false})
            round(color);inputs.lightColor=color
            color.FocusLost:Connect(function()
                local hex=color.Text:match("^#?(%x%x%x%x%x%x)$")
                if hex then settings.lightColor=Color3.fromHex(hex);settings.lightColorAuto=false end
                syncFields();apply()
            end)
        end
        if key=="flameBlinkHz" then
            local checkRow=row(27,"flame");label(checkRow,"Blink",160,27)
            blinkToggle=button(checkRow,"",24,24);blinkToggle.Name="FlameBlink";blinkToggle.Position=UDim2.fromOffset(243,1)
            blinkToggle.Activated:Connect(function()if not (settings.flameColorMode=="queue" and Preview.SupportsColorMode(settings.flameStyle)) then settings.flameBlink=not settings.flameBlink;apply()end end)
        end
        local line=row(27,group);label(line,title,160,27)
        local minus=button(line,"−",22,26);minus.Position=UDim2.fromOffset(162,0)
        local input=make(line,"TextBox",{Position=UDim2.fromOffset(186,0),Size=UDim2.fromOffset(57,26),
            TextColor3=INK,BackgroundColor3=TILE,BorderSizePixel=0,TextSize=12,Font=Enum.Font.Gotham,
            ClearTextOnFocus=false})
        input.Name=key;round(input);inputs[key]=input
        local plus=button(line,"+",22,26);plus.Position=UDim2.fromOffset(245,0)
        local function set(value)
            if value and value==value and math.abs(value)<math.huge then
                 settings[key]=math.clamp(value,lo,hi)
                 if key=="spiralCount" then settings[key]=math.round(settings[key]) end
                 if key=="particleSpeed" then settings.particleSpeedAuto=false end
              end
            syncFields();apply()
        end
        minus.Activated:Connect(function()set(settings[key]-step)end)
        plus.Activated:Connect(function()set(settings[key]+step)end)
        input.FocusLost:Connect(function()set(tonumber(input.Text))end)
    end
    PresetPanel.Create(presetRow,function()return Preview.Encode(settings)end,function(preset)
        Preview.RememberStyle(drafts,settings)
        settings=Preview.Normalize(preset);paletteIndex=1
        syncFields();apply()
    end,initialCatalog,initialPresetState)

    glowButton.Activated:Connect(function()settings.glow=not settings.glow;apply()end)
    spiralButton.Activated:Connect(function()settings.spiral=not settings.spiral;apply()end)
    spiralAutoButton.Activated:Connect(function()settings.spiralColorAuto=not settings.spiralColorAuto;syncFields();apply()end)
    flameButton.Activated:Connect(function()settings.flame=not settings.flame;apply()end)
    speedAutoButton.Activated:Connect(function()settings.particleSpeedAuto=not settings.particleSpeedAuto;apply()end)
    mode.Activated:Connect(function()
        local index=table.find(Preview.Styles,settings.flameStyle) or 1
        local nextStyle=Preview.Styles[index%#Preview.Styles+1]
        settings=Preview.SwitchStyle(drafts,settings,nextStyle);paletteIndex=1
        syncFields();apply()
    end)
    local function layout()
        local p=coin.AbsolutePosition-gui.AbsolutePosition
        local size=gui.AbsoluteSize
        local x=math.clamp(p.X,0,math.max(0,size.X-66))
        local y=p.Y+coin.AbsoluteSize.Y+4
        if y+27>size.Y then y=p.Y-31 end
        y=math.clamp(y,0,math.max(0,size.Y-27))
        toggle.Position=UDim2.fromOffset(x,y)
        local w=math.min(294,math.max(1,size.X-12))
        local h=math.min(420,math.max(1,size.Y-12))
        local below=y+31
        local py=if below+h<=size.Y then below else math.max(6,y-h-4)
        panel.Position=UDim2.fromOffset(math.clamp(x,0,math.max(0,size.X-w)),py)
        panel.Size=UDim2.fromOffset(w,h)
        toggle.Visible=wallet.Enabled
        if not wallet.Enabled then panel.Visible=false;wheel.Release() end
    end
    toggle.Activated:Connect(function()panel.Visible=not panel.Visible;layout()end)
    close.Activated:Connect(function()panel.Visible=false;wheel.Release() end)
    panel:GetPropertyChangedSignal("Visible"):Connect(function()
        if not panel.Visible then wheel.Release() end
        playerGui:SetAttribute("Game1WeaponFxPreviewActive",if panel.Visible then true else nil)
        refreshWeapon()
    end)
    for _,watch in {{coin,"AbsolutePosition"},{coin,"AbsoluteSize"},{gui,"AbsoluteSize"},{gui,"AbsolutePosition"},{wallet,"Enabled"}}do
        table.insert(links,watch[1]:GetPropertyChangedSignal(watch[2]):Connect(layout))
    end
    table.insert(links,player.CharacterAdded:Connect(bindActor))
    table.insert(links,player.CharacterRemoving:Connect(function(c)if c==actor then bindActor(nil)end end))
    gui.Destroying:Once(function()
        disposed=true
        playerGui:SetAttribute("Game1WeaponFxPreviewActive",nil)
        wheel.Destroy()
        clear()
        clearModelLinks()
        for _,link in ipairs(actorLinks)do link:Disconnect()end
        for _,link in ipairs(links)do link:Disconnect()end
    end)
    playerGui:SetAttribute("Game1WeaponFxPreviewActive",if panel.Visible then true else nil)
    layout();syncFields();bindActor(player.Character)
end
return table.freeze(Debug)
