-- Read-only card from the same registered catalog as the inventory.
local TextService=game:GetService("TextService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Rarity=require(Shared:WaitForChild("items"):WaitForChild("ItemRarity"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Bindings=require(script.Parent:WaitForChild("HotbarBindings"))
local Quantity=require(script.Parent:WaitForChild("ItemQuantity"))
local Popup = {}
local SURFACE = Color3.fromRGB(14,15,18)
local BORDER = Color3.fromRGB(87,73,48)
local QUALITY_GOLD = Color3.fromRGB(255,217,102)
local QUALITY_EMPTY = Color3.fromRGB(107,101,112)
local STAR= utf8.char(0x2605)
local PAD,GAP,CLOSE=10,5,26
local FONT=Enum.Font.GothamBold
local function measure(value,size,width)
    local bounds=TextService:GetTextSize(value,size,FONT,Vector2.new(width or 10000,10000))
    return math.ceil(bounds.X)+1, math.ceil(bounds.Y)+2
end
local function text(parent, kind, name, size, color)
    local label = Instance.new(kind)
    label.Name = name
    label.AutoLocalize = false
    label:SetAttribute("Game1ManualLocale",true)
    label.TextSize = size
    label.Font = FONT
    label.TextColor3 = color
    label.Text = ""
    label.BackgroundTransparency = 1
    label.BorderSizePixel = 0
    label.ZIndex = 12
    label.Parent = parent
    return label
end
local function shape(parent, size)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,size)
    corner.Parent = parent
end

function Popup.Create(gui, buttonStyle)
    local card = Instance.new("Frame")
    card.Name = "InventoryItemInfo"
    card.BackgroundColor3 = SURFACE
    card.BorderSizePixel = 0
    card.Active = true
    card.Visible = false
    card.ZIndex = 11
    card.Parent = gui
    shape(card,8)
    local stroke = Instance.new("UIStroke")
    stroke.Color = BORDER
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = card
    local gold=buttonStyle.Accent
    local close = text(card,"TextButton","Dismiss",19,gold)
    close.BackgroundColor3 = buttonStyle.Fill
    close.BackgroundTransparency = 0
    close.AnchorPoint = Vector2.new(1,0)
    close.Position = UDim2.new(1,-PAD,0,PAD)
    close.Size = UDim2.fromOffset(CLOSE,CLOSE)
    close.Text = "×"
    shape(close,6)
    local title = text(card,"TextLabel","ItemName",16,gold)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextWrapped = true
    title.TextTruncate = Enum.TextTruncate.AtEnd
    local summary = text(card,"TextLabel","ItemSummary",13,gold)
    summary.TextXAlignment = Enum.TextXAlignment.Left
    summary.TextTruncate = Enum.TextTruncate.AtEnd
    summary.TextWrapped = true
    local quality=Instance.new("Frame")
    quality.Name="ItemQuality"
    quality.BackgroundTransparency=1
    quality.Visible=false
    quality.ZIndex=12
    quality.Parent=card
    local qualityLabel=text(quality,"TextLabel","QualityLabel",13,gold)
    qualityLabel.TextXAlignment=Enum.TextXAlignment.Left
    local stars={}
    for i=1,5 do
        local star=text(quality,"TextLabel","Star"..i,15,QUALITY_EMPTY)
        star.Text=STAR
        star.Active=false
        star.Interactable=false
        star.Size=UDim2.fromOffset(17,17)
        star.Position=UDim2.fromOffset((i-1)*17,0)
        stars[i]=star
    end
    local rarityLabel=text(card,"TextLabel","RarityLabel",13,gold)
    rarityLabel.TextXAlignment=Enum.TextXAlignment.Left
    local rarityValue=text(card,"TextLabel","RarityValue",13,gold)
    rarityValue.TextXAlignment=Enum.TextXAlignment.Left
    local details = Instance.new("ScrollingFrame")
    details.Name = "DescriptionScroll"
    details.BackgroundTransparency = 1
    details.BorderSizePixel = 0
    details.ScrollBarThickness = 4
    details.ScrollingDirection = Enum.ScrollingDirection.Y
    details.AutomaticCanvasSize = Enum.AutomaticSize.None
    details.CanvasSize = UDim2.fromOffset(0,0)
    details.ZIndex = 12
    details.Parent = card
    local description = text(details,"TextLabel","ItemDescription",14,gold)
    description.AutomaticSize = Enum.AutomaticSize.None
    description.TextXAlignment = Enum.TextXAlignment.Left
    description.TextYAlignment = Enum.TextYAlignment.Top
    description.TextWrapped = true
    local use = text(card,"TextButton","ItemAction",14,buttonStyle.Accent)
    use.BackgroundColor3 = buttonStyle.SelectedFill
    use.BackgroundTransparency = 0
    shape(use,7)
    local upgrade=text(card,"TextButton","UpgradeWeapon",13,buttonStyle.Accent)
    upgrade.BackgroundColor3=buttonStyle.SelectedFill;upgrade.BackgroundTransparency=0;shape(upgrade,7)
    local warning=text(card,"TextLabel","UpgradeWarning",12,gold)
    warning.TextColor3=Color3.fromRGB(236,161,119);warning.TextWrapped=true
    local labels = {use={"Use","Использовать"},equip={"Equip","Экипировать"},unequip={"Unequip","Снять"}}
    local prior, item, action, busy
    local width,height,scale,touch=1280,720,1,false
    local layoutKey
    local function layout()
        if not item then return end
        local key=table.concat({width,height,scale,tostring(touch),title.Text,summary.Text,description.Text,use.Text,qualityLabel.Text,rarityLabel.Text,rarityValue.Text,tostring(quality.Visible),upgrade.Text,warning.Text,tostring(upgrade.Visible)},"\0")
        if key==layoutKey then return end
        layoutKey=key
        local desktop=not touch and width>=780 and height>=590
        local maxWidth=math.max(1,math.min(width-20,if desktop then math.floor(216*scale) else 348))
        local headWidth=measure(title.Text,title.TextSize)+CLOSE+GAP
        local sumWidth=measure(summary.Text,summary.TextSize)
        local descWidth=measure(description.Text,description.TextSize)
        local qualityWidth=if quality.Visible then measure(qualityLabel.Text,qualityLabel.TextSize)+GAP+85 else 0
        local rarityWidth=if rarityLabel.Visible then measure(rarityLabel.Text,rarityLabel.TextSize)+GAP+measure(rarityValue.Text,rarityValue.TextSize) else 0
        local actionWidth=math.max(if action then measure(use.Text,use.TextSize)+20 else 0,if upgrade.Visible then measure(upgrade.Text,upgrade.TextSize)+12 else 0)
        local bodyWidth=math.max(1,math.min(maxWidth-2*PAD,math.max(116,headWidth,sumWidth,descWidth,actionWidth,qualityWidth,rarityWidth)))
        local cardWidth=bodyWidth+2*PAD
        local titleWidth=math.max(1,bodyWidth-CLOSE-GAP)
        local _,titleHeight=measure(title.Text,title.TextSize,titleWidth)
        titleHeight=math.max(CLOSE,math.min(60,titleHeight))
        title.Position=UDim2.fromOffset(PAD,PAD)
        title.Size=UDim2.fromOffset(titleWidth,titleHeight)
        local y=PAD+titleHeight+GAP
        if summary.Visible then
            local _,summaryHeight=measure(summary.Text,summary.TextSize,bodyWidth)
            summaryHeight=math.min(summaryHeight,36)
            summary.Position=UDim2.fromOffset(PAD,y)
            summary.Size=UDim2.fromOffset(bodyWidth,summaryHeight)
            y+=summaryHeight+GAP
        end
        if quality.Visible then
            local labelWidth=measure(qualityLabel.Text,qualityLabel.TextSize)
            local columns=math.min(17,math.max(1,math.floor((bodyWidth-labelWidth-GAP)/5)))
            quality.Position=UDim2.fromOffset(PAD,y)
            quality.Size=UDim2.fromOffset(bodyWidth,17)
            qualityLabel.Position=UDim2.fromOffset(0,0)
            qualityLabel.Size=UDim2.fromOffset(labelWidth,17)
            for i,star in ipairs(stars) do
                star.Position=UDim2.fromOffset(labelWidth+GAP+(i-1)*columns,0)
                star.Size=UDim2.fromOffset(columns,17)
                star.TextSize=math.min(15,columns)
            end
            y+=17+GAP
        end
        if rarityLabel.Visible then
            local labelWidth=measure(rarityLabel.Text,rarityLabel.TextSize)
            rarityLabel.Position=UDim2.fromOffset(PAD,y)
            rarityLabel.Size=UDim2.fromOffset(labelWidth,17)
            rarityValue.Position=UDim2.fromOffset(PAD+labelWidth+GAP,y)
            rarityValue.Size=UDim2.fromOffset(math.max(1,bodyWidth-labelWidth-GAP),17)
            y+=17+GAP
        end
        local warningHeight=if upgrade.Visible then select(2,measure(warning.Text,warning.TextSize,bodyWidth)) else 0
        local footer=(if action then 34+GAP else 0)+(if upgrade.Visible then 34+warningHeight+2*GAP else 0)
        local maxHeight=math.max(1,math.min(360,height-24))
        details.Visible=true
        local _,wanted=measure(description.Text,description.TextSize,math.max(1,bodyWidth-6))
        local visibleHeight=math.min(wanted,math.max(1,maxHeight-y-footer-PAD))
        details.Position=UDim2.fromOffset(PAD,y)
        details.Size=UDim2.fromOffset(bodyWidth,visibleHeight)
        description.Size=UDim2.fromOffset(math.max(1,bodyWidth-6),wanted)
        details.CanvasSize=UDim2.fromOffset(0,wanted)
        details.ScrollBarThickness=if wanted>visibleHeight then 4 else 0
        y+=visibleHeight
        if action then
            y+=GAP
            use.Position=UDim2.fromOffset(PAD,y)
            use.Size=UDim2.fromOffset(bodyWidth,34)
            y+=34
        end
        if upgrade.Visible then
            y+=GAP;upgrade.Position=UDim2.fromOffset(PAD,y);upgrade.Size=UDim2.fromOffset(bodyWidth,34);y+=34+GAP
            warning.Position=UDim2.fromOffset(PAD,y);warning.Size=UDim2.fromOffset(bodyWidth,warningHeight);y+=warningHeight
        end
        local cardHeight=y+PAD
        card.Size=UDim2.fromOffset(cardWidth,cardHeight)
        card.AnchorPoint=Vector2.new(0,0)
        local left=if desktop then width*.5-340*scale else (width-cardWidth)/2
        local top=if desktop then height*.46+94*scale else height*.44-cardHeight/2
        card.Position=UDim2.fromOffset(math.clamp(left,8,math.max(8,width-cardWidth-8)),math.clamp(top,8,math.max(8,height-cardHeight-8)))
    end
    local function draw()
        card.Visible = item ~= nil
        if not item then prior = nil; return end
        local lang = if Language.Current()=="ru-ru" then 2 else 1
        local key = "items." .. item.slug
        local template = item.itemId and Catalog.Get(item.itemId)
        title.Text = if Language.Has(key) then Language.Translate(key)
            elseif item.name and item.name~="" then item.name else item.slug
        local rank=item.upgradeRank or 0
        if rank>0 then title.Text=title.Text.." +"..rank end
        local tier=Rarity.DefinedTier(template)
        title.TextColor3=if not tier or tier=="common" then gold else Rarity.Color(template)
        rarityLabel.Visible=tier~=nil
        rarityValue.Visible=tier~=nil
        rarityLabel.Text=if lang==2 then "Редкость:" else "Rarity:"
        rarityValue.Text=if tier then tier:sub(1,1):upper()..tier:sub(2) else ""
        rarityValue.TextColor3=Rarity.Color(template)
        local amount=Quantity.VisibleCount(item)
        summary.Visible=amount~=nil
        summary.Text=if amount then (if lang==2 then "Количество: " else "Quantity: ")..tostring(amount) else ""
        qualityLabel.Text=if lang==2 then "Качество:" else "Quality:"
        local q=item.quality
        quality.Visible=type(q)=="number" and q%1==0 and q>=1 and q<=5
        if quality.Visible then
            for i,star in ipairs(stars) do star.TextColor3=if i<=q then QUALITY_GOLD else QUALITY_EMPTY end
        end
        local canUpgrade=type(item.upgradeScrollId)=="number" and type(item.upgradeMax)=="number"
        if canUpgrade then
            summary.Visible=true
            summary.Text=(if lang==2 then "Атака: " else "Attack: ")..tostring(item.weaponAttack).."  ·  "..item.upgradeGrade
                ..(if lang==2 then "\nСвитки: " else "\nScrolls: ")..item.upgradeScrollCount
        end
        upgrade.Visible=canUpgrade;warning.Visible=canUpgrade
        local maxed=canUpgrade and rank>=item.upgradeMax
        upgrade.Text=if not canUpgrade then "" elseif maxed then (if lang==2 then "Максимум" else "Maximum")
            else (if lang==2 then "Улучшить +" else "Upgrade +")..(rank+1).." ("..item.upgradeChance.."%)"
        warning.Text=if not canUpgrade or maxed then "" elseif item.upgradeChance==100 then (if lang==2 then "Безопасно" else "Safe upgrade")
            else (if lang==2 then "Неудача: сброс до +" else "Failure resets to +")..tostring(item.upgradeFailureRank or rank)
        warning.TextColor3=if canUpgrade and item.upgradeChance==100 then Color3.fromRGB(105,220,155) else Color3.fromRGB(236,161,119)
        local enabled=canUpgrade and not maxed and item.upgradeScrollCount>0 and not busy
        upgrade.Active=enabled;upgrade.Interactable=enabled;upgrade.AutoButtonColor=enabled;upgrade.BackgroundTransparency=if enabled then 0 else .5
        local descriptionKey = key .. ".description"
        local content = if Language.Has(descriptionKey) then Language.Translate(descriptionKey)
            elseif template and type(template.description)=="string" and template.description~="" then template.description
            else ""
        description.Text=if content:match("%S") then content else "-"
        local id = Bindings.Identity(item)
        if id ~= prior then details.CanvasPosition=Vector2.new(0,0); prior=id end
        use.Visible = action ~= nil
        use.Text = if action then labels[action][lang] else ""
        use.Active = not busy
        use.Interactable = not busy
        use.AutoButtonColor = not busy
        use.BackgroundTransparency = if busy then .45 else 0
        layout()
    end
    return {
        Root=card, Close=close, Use=use, Upgrade=upgrade,
        Render=function(row, selectedAction, pending) item,action,busy=row,selectedAction,pending;draw() end,
        Relocalize=draw,
        Resize=function(w,h,s,t)
            width,height,scale,touch=w,h,s,t
            local truncate=if touch then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd
            close.TextTruncate,use.TextTruncate=truncate,truncate
            layout()
        end,
    }
end

return table.freeze(Popup)
