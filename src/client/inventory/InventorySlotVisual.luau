-- Shared visual slot: independent hotbar key and item count overlays.
local TextService = game:GetService("TextService")
local CooldownOverlay = require(script.Parent:WaitForChild("SkillCooldownOverlay"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Quantity=require(script.Parent:WaitForChild("ItemQuantity"))
local GradeBadge = require(script.Parent:WaitForChild("ItemGradeBadge"))
local Visual = {}
local ICON_INSET = 3 -- screen pixels, independent of the inventory UIScale
local BADGE_FONT = Enum.Font.BuilderSansExtraBold
local KEY_FONT_SIZE = 20 -- half the previous 39 px key label, rounded
local QUALITY_STAR = utf8.char(0x2605)
local QUALITY_GOLD = Color3.fromRGB(255,217,102)
local QUALITY_EMPTY = Color3.fromRGB(107,101,112)
local COUNT_FONT_SIZE = 33 -- round(2.5 × 13 px)
local SHORTCUT_COUNT_FONT_SIZE = math.round(COUNT_FONT_SIZE / 1.5)
local UNWRAPPED = Vector2.new(10000, 10000)

local function textLabel(parent, name)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.AutoLocalize = false
    label.Active = false
    label.Selectable = false
    label.BorderSizePixel = 0
    label.Parent = parent
    return label
end

local function fitText(value, preferred, width, height)
    local ideal = TextService:GetTextSize(value, preferred, BADGE_FONT, UNWRAPPED)
    if ideal.X <= width and ideal.Y <= height then return preferred, ideal end
    local lo, hi = 1, preferred - 1
    local best, bounds = nil, nil
    while lo <= hi do
        local size = math.floor((lo + hi) / 2)
        local measured = TextService:GetTextSize(value, size, BADGE_FONT, UNWRAPPED)
        if measured.X <= width and measured.Y <= height then
            best, bounds, lo = size, measured, size + 1
        else
            hi = size - 1
        end
    end
    return best, bounds
end

function Visual.Create(parent, name, z, theme, stubLetters, shortcutKey, equipmentSlot, dragPreview)
    local isShortcut = shortcutKey ~= nil
    local showShortcut = isShortcut
    local button = Instance.new(if dragPreview then "Frame" else "TextButton")
    button.Name = name
    if dragPreview then
        button.Interactable=false
        button:SetAttribute("WorldInputPassthrough",true)
    else
        button.Text=""
        button.AutoButtonColor=false
    end
    button.Active=not dragPreview
    button.Selectable = false
    button.ClipsDescendants = true
    button.BorderSizePixel = 0
    button.BackgroundColor3 = theme.Empty
    button.BackgroundTransparency = if equipmentSlot and theme.EquipmentFill then 0 else theme.FillTransparency
    button.ZIndex = z
    local stroke
    if theme.Border then
        stroke = Instance.new("UIStroke")
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Color = theme.Border
        stroke.Thickness = 1
        stroke.Parent = button
    end
    local assignmentStroke
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,0)
    corner.Parent = button
    button.Parent = parent

    local badge
    if not dragPreview then
        badge = textLabel(button, if isShortcut then "ShortcutKey" elseif equipmentSlot then "LinkedHands" else "ItemCount")
        badge.Font = BADGE_FONT
        badge.Text = shortcutKey or ""
        badge.Visible = false
        badge.ZIndex = z + (if isShortcut then 5 else 3)
        badge.AnchorPoint = Vector2.new(1, 1)
        if equipmentSlot then
            badge.BackgroundColor3 = theme.Badge.Background
            badge.TextColor3 = theme.Badge.Text
            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(0, 3)
            corner.Parent = badge
        else
            badge.BackgroundTransparency = 1
            badge.TextColor3 = theme.Badge.Background
            badge.TextStrokeColor3 = theme.Badge.Text
            badge.TextStrokeTransparency = 0.45
            badge.TextXAlignment = Enum.TextXAlignment.Right
            badge.TextYAlignment = Enum.TextYAlignment.Bottom
            badge.Position = UDim2.fromScale(1, 1)
        end
    end

    local shortcutCount
    if isShortcut and not dragPreview then
        shortcutCount = textLabel(button, "ItemCount")
        shortcutCount.Font = BADGE_FONT
        shortcutCount.Text = ""
        shortcutCount.Visible = false
        shortcutCount.ZIndex = z + 5
        shortcutCount.BackgroundTransparency = 1
        shortcutCount.TextColor3 = theme.Badge.Background
        shortcutCount.TextStrokeColor3 = theme.Badge.Text
        shortcutCount.TextStrokeTransparency = .45
        shortcutCount.AnchorPoint = Vector2.new(0,0)
        shortcutCount.Position = UDim2.fromOffset(0,0)
        shortcutCount.TextXAlignment = Enum.TextXAlignment.Left
        shortcutCount.TextYAlignment = Enum.TextYAlignment.Top
    end

    local size, scale, iconLimit, fitSocialArt = 0, 1, nil, nil
    local icon, currentIcon, placeholder, socialIcon, currentSocial
    local cooldownView, iconSize = nil, 0
    local qualityRow, qualityStars, qualityValue, qualityHeight = nil, nil, nil, 0
    local badgeHeight, countHeight = 0, 0
    local upgradeBadge,upgradeRank
    local gradeView, gradeValue, gradeColor, gradeHeight, gradeWidth = nil, nil, nil, 0, 0
    local drawnItem
    local function layoutGrade()
        if gradeValue and gradeColor and drawnItem and not gradeView then
            gradeView = GradeBadge.Create(button)
        end
        if gradeView then
            gradeHeight,gradeWidth = gradeView.Layout(if drawnItem then gradeValue else nil,gradeColor,size,scale)
        end
    end
    local function layoutUpgrade()
        if not upgradeBadge then return end
        upgradeBadge.Visible=upgradeRank~=nil
        local h=math.max(1,math.min(18,math.floor(size*.33)))
        upgradeBadge.TextSize=h;upgradeBadge.Size=UDim2.fromOffset(math.max(1,size-2),h+2)
        -- Keep the existing top-right enhancement count unless a long grade would collide.
        local bounds = if upgradeRank then TextService:GetTextSize("+"..upgradeRank,h,BADGE_FONT,UNWRAPPED) else nil
        local below = gradeWidth > 0 and bounds and gradeWidth + bounds.X + 2 > size
        upgradeBadge.AnchorPoint=Vector2.new(1,if below then 1 else 0)
        upgradeBadge.Position=UDim2.new(1,-1,if below then 1 else 0,if below then -1 else 0)
    end
    local function layoutBadge()
        if shortcutCount then
            local fontSize, bounds
            if shortcutCount.Text ~= "" and size > 0 then
                fontSize,bounds=fitText(shortcutCount.Text,SHORTCUT_COUNT_FONT_SIZE,size,math.floor(size*.5))
            end
            shortcutCount.Visible=fontSize~=nil
            countHeight=if bounds then math.ceil(bounds.Y) else 0
            if fontSize and bounds then
                shortcutCount.TextSize=fontSize
                shortcutCount.Size=UDim2.fromOffset(math.ceil(bounds.X),countHeight)
            end
        end
        if not badge then return end
        local margin = if equipmentSlot then math.ceil(2 / scale) else 0
        local padX = if equipmentSlot then math.ceil(2 / scale) else 0
        local padY = if equipmentSlot then math.ceil(1 / scale) else 0
        local maxWidth = size - 2 * (margin + padX)
        local maxHeight = math.min(size - 2 * margin, math.floor(size * (if isShortcut then 0.86 else 0.57))) - 2 * padY
        local fontSize, bounds
        if badge.Text ~= "" and maxWidth > 0 and maxHeight > 0 then
            fontSize, bounds = fitText(badge.Text, if isShortcut then KEY_FONT_SIZE else COUNT_FONT_SIZE, maxWidth, maxHeight)
        end
        badge.Visible = fontSize ~= nil
        if fontSize and bounds then
            badgeHeight = math.ceil(bounds.Y) + 2 * padY
            badge.TextSize = fontSize
            badge.Size = UDim2.fromOffset(math.ceil(bounds.X) + 2 * padX, badgeHeight)
            if equipmentSlot then badge.Position = UDim2.new(1, -margin, 1, -margin) end
        else
            badgeHeight = 0
        end
    end
    local function layoutArt()
        layoutGrade()
        layoutUpgrade()
        local inset = math.ceil(ICON_INSET / scale)
        local artSize = math.max(0, size - 2 * inset)
        if iconLimit then artSize = math.min(size, iconLimit) end
        iconSize = artSize
        if cooldownView then cooldownView.Resize(artSize) end
        if icon then
            icon.Size = UDim2.fromOffset(artSize, artSize)
            icon.Visible = artSize > 0
        end
        if socialIcon then
            socialIcon.Size = if iconLimit or fitSocialArt then UDim2.fromOffset(artSize,artSize) else UDim2.fromScale(1,1)
        end
        qualityHeight = if qualityValue then math.max(1, math.min(18, math.floor(size*.27))) else 0
        if qualityRow then
            local keyWidth = if isShortcut and badge and badge.Visible then badge.Size.X.Offset else 0
            local width = math.max(0, size - 2 - keyWidth)
            qualityRow.Visible = qualityValue ~= nil and width >= 5 and qualityHeight > 0
            qualityRow.Position = UDim2.fromOffset(1, if isShortcut then size-qualityHeight else 0)
            qualityRow.Size = UDim2.fromOffset(width, qualityHeight)
            if qualityRow.Visible then
                local cellWidth = math.floor(width / 5)
                local fontSize = fitText(QUALITY_STAR, qualityHeight, cellWidth, qualityHeight)
                for i, star in ipairs(qualityStars) do
                    star.Position = UDim2.fromOffset((i-1)*cellWidth, 0)
                    star.Size = UDim2.fromOffset(cellWidth, qualityHeight)
                    star.TextSize = fontSize or 1
                    star.Visible = fontSize ~= nil
                end
            end
        end
        if placeholder then
            local bottom = if badgeHeight > 0 then badgeHeight + (if equipmentSlot then inset + 1 else 1) else inset
            local top = if isShortcut then math.max(inset,countHeight) else math.max(inset+qualityHeight,gradeHeight+inset)
            if isShortcut then bottom=math.max(bottom,qualityHeight) end
            local usableWidth, usableHeight = math.max(0, size - 2 * inset), math.max(0, size - top - bottom)
            -- Unillustrated items still have a visible name even in the smallest slot.
            if isShortcut and usableHeight < 6 then usableHeight=math.max(6,size-top); bottom=0 end
            placeholder.Position = UDim2.fromOffset(inset, top)
            placeholder.Size = UDim2.fromOffset(usableWidth, usableHeight)
            placeholder.Visible = placeholder.Text ~= "" and usableWidth > 0 and usableHeight > 0
        end
    end

    return table.freeze({
        Button = button,
        Stroke = stroke,
        SetAssignmentFrame = function(enabled, color)
            if enabled and not assignmentStroke then
                assignmentStroke = Instance.new("UIStroke")
                assignmentStroke.Name = "AssignmentFrame"
                assignmentStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                assignmentStroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
                assignmentStroke.Thickness = 1
                assignmentStroke.Color = color
                assignmentStroke.Parent = button
            end
            if assignmentStroke then assignmentStroke.Enabled = enabled end
        end,
        SetMobileBorder = function(mobile, scale)
            if stroke then stroke.Thickness = if mobile then 1/scale else 1 end
            corner.CornerRadius = UDim.new(0,if mobile then 2/scale else (equipmentSlot and theme.EquipmentCornerPx or 0))
        end,
        Resize = function(newSize, newScale, newIconLimit, newFitSocialArt)
            if size == newSize and scale == newScale and iconLimit == newIconLimit and fitSocialArt == newFitSocialArt then return end
            size, scale, iconLimit, fitSocialArt = newSize, newScale, newIconLimit, newFitSocialArt
            layoutBadge()
            layoutArt()
        end,
        SetShortcutVisible = function(visible)
            if not isShortcut or showShortcut==visible then return end
            showShortcut=visible
            badge.Text=if visible then shortcutKey else ""
            layoutBadge()
            layoutArt()
        end,
        SetCooldown = function(remaining, duration)
            if remaining > 0 and not cooldownView then
                cooldownView = CooldownOverlay.Create(button)
                cooldownView.Resize(iconSize)
            end
            if cooldownView then cooldownView.Draw(remaining, duration) end
        end,
        SetGrade = function(grade,color)
            if gradeValue == grade and gradeColor == color then return end
            gradeValue,gradeColor = grade,color
            layoutArt()
        end,
        Draw = function(item, linked)
            drawnItem = item
            local rank=item and item.upgradeRank
            upgradeRank=if type(rank)=="number" and rank>0 then rank else nil
            if upgradeRank and not upgradeBadge then
                upgradeBadge=textLabel(button,"UpgradeRank")
                upgradeBadge.Font=BADGE_FONT;upgradeBadge.BackgroundTransparency=1;upgradeBadge.TextColor3=QUALITY_GOLD
                upgradeBadge.TextStrokeColor3=Color3.new(0,0,0);upgradeBadge.TextStrokeTransparency=.1
                upgradeBadge.ZIndex=z+6;upgradeBadge.AnchorPoint=Vector2.new(1,0);upgradeBadge.Position=UDim2.new(1,-1,0,0)
                upgradeBadge.TextXAlignment=Enum.TextXAlignment.Right;upgradeBadge.Interactable=false
            end
            if upgradeBadge then upgradeBadge.Text=if upgradeRank then "+"..upgradeRank else "" end
            local q=item and item.quality
            qualityValue=if type(q)=="number" and q>=1 and q<=5 and q%1==0 then q else nil
            -- Five independent glyphs, no RichText/TextScaled rendering dependency.
            if qualityValue and not qualityRow then
                qualityRow = Instance.new("Frame")
                qualityRow.Name = "FishQuality"
                qualityRow.BackgroundTransparency = 1
                qualityRow.BorderSizePixel = 0
                qualityRow.Active = false
                qualityRow.Interactable = false
                qualityRow.ZIndex = button.ZIndex + 6
                qualityRow.Parent = button
                qualityStars = {}
                for i=1,5 do
                    local star = textLabel(qualityRow, "Star"..i)
                    star.BackgroundTransparency = 1
                    star.Text = QUALITY_STAR
                    star.Font = BADGE_FONT
                    star.TextScaled = false
                    star.TextStrokeColor3 = Color3.fromRGB(0,0,0)
                    star.TextStrokeTransparency = .2
                    star.ZIndex = button.ZIndex + 7
                    star.Interactable = false
                    qualityStars[i] = star
                end
            end
            if qualityStars and qualityValue then
                for i,star in ipairs(qualityStars) do
                    star.TextColor3 = if i <= qualityValue then QUALITY_GOLD else QUALITY_EMPTY
                end
            end
            local count=Quantity.VisibleCount(item)
            local countValue=if count then tostring(count) else ""
            local badgeValue = if isShortcut then (if showShortcut then shortcutKey else "")
                elseif equipmentSlot then (if linked then (if Language.Current() == "ru-ru" then "Занята" else "In use") else "")
                else countValue
            local changed = badge and badge.Text ~= badgeValue
            if changed then badge.Text=badgeValue end
            if shortcutCount and shortcutCount.Text~=countValue then
                shortcutCount.Text=countValue
                changed=true
            end
            if changed then layoutBadge() end
            local registered = item and (item.itemId ~= nil or item.skillId ~= nil)
            local key = registered and item.iconKey
            if dragPreview and item and not registered then
                -- An authored atlas slice for this exact legacy model may
                -- exist even when the starter slot has no registered item ID.
                key = if Icons.Has(item.slug) then item.slug else nil
            end
            -- A hand silhouette is a placeholder for an empty equipment slot, not the item's own art.
            if not item and not linked and type(equipmentSlot) == "string" then key = equipmentSlot end
            local showIcon = type(key) == "string" and key ~= "" and Icons.Has(key)
            if item and item.socialSlot then
                if not socialIcon then
                    socialIcon = Instance.new("ImageLabel")
                    socialIcon.BackgroundTransparency = 1
                    socialIcon.AnchorPoint = Vector2.new(.5,.5)
                    socialIcon.Position = UDim2.fromScale(.5,.5)
                    socialIcon.Size = UDim2.fromScale(1,1)
                    socialIcon.ZIndex = button.ZIndex + 1
                    socialIcon.Parent = button
                end
                if currentSocial~=item then
                    currentSocial=item
                    Icons.ApplyEmoteRegion(socialIcon,item.iconKey,Vector2.new(item.socialX,item.socialY))
                end
            end
            if socialIcon then socialIcon.Visible = item ~= nil and item.socialSlot ~= nil end
            local resolvedKey = if showIcon then key else nil
            if currentIcon ~= resolvedKey then
                if icon then icon:Destroy(); icon = nil end
                currentIcon = resolvedKey
                if resolvedKey then
                    icon = Instance.new("Frame")
                    icon.Name = "MaterialIcon"
                    icon.BackgroundTransparency = 1
                    icon.BorderSizePixel = 0
                    icon.Active = false
                    icon.ZIndex = button.ZIndex
                    icon.AnchorPoint = Vector2.new(0.5, 0.5)
                    icon.Position = UDim2.fromScale(0.5, 0.5)
                    icon.Parent = button
                    Icons.Mount(icon, resolvedKey, nil, 1, nil, if not item and equipmentSlot then .42 else nil)
                end
            end
            local fallback = ""
            if registered and not showIcon then
                local textKey = "items." .. item.slug
                fallback = if not item.skillId and Language.Has(textKey) then Language.Translate(textKey)
                    elseif type(item.name) == "string" and item.name ~= "" then item.name else item.slug
            elseif item and not registered and not showIcon then
                fallback = stubLetters[item.weaponType] or ""
            end
            if fallback ~= "" and not placeholder then
                placeholder = textLabel(button, "ItemPlaceholder")
                placeholder.BackgroundTransparency = 1
                placeholder.TextColor3 = theme.Ink
                placeholder.Font = Enum.Font.GothamBold
                placeholder.TextScaled = true
                placeholder.TextWrapped = true
                placeholder.ZIndex = button.ZIndex + 1
            end
            if placeholder then placeholder.Text = fallback end
            button.BackgroundColor3 = if equipmentSlot and theme.EquipmentFill then theme.EquipmentFill
                elseif item and item.socialSlot then theme.Empty elseif registered and not showIcon then theme.Unillustrated
                elseif item and not registered then theme.Legacy else theme.Empty
            layoutArt()
        end,
    })
end

return table.freeze(Visual)
