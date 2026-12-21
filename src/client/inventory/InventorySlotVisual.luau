-- A shared visual slot. Hotbar key overlays never read inventory quantities.
local TextService = game:GetService("TextService")
local CooldownOverlay = require(script.Parent:WaitForChild("SkillCooldownOverlay"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Visual = {}
local ICON_INSET = 3 -- screen pixels, independent of the inventory UIScale
local BADGE_FONT = Enum.Font.BuilderSansExtraBold
local KEY_FONT_SIZE = 20 -- half the previous 39 px key label, rounded
local COUNT_FONT_SIZE = 33 -- round(2.5 × 13 px)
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

    local size, scale, iconLimit, fitSocialArt = 0, 1, nil, nil
    local icon, currentIcon, placeholder, socialIcon, currentSocial
    local cooldownView, iconSize = nil, 0
    local badgeHeight = 0
    local function layoutBadge()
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
        if placeholder then
            local bottom = if badgeHeight > 0 then badgeHeight + (if equipmentSlot then inset + 1 else 1) else inset
            local usableWidth, usableHeight = math.max(0, size - 2 * inset), math.max(0, size - inset - bottom)
            placeholder.Position = UDim2.fromOffset(inset, inset)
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
        Draw = function(item, linked)
            local badgeValue = if isShortcut then (if showShortcut then shortcutKey else "")
                elseif equipmentSlot then (if linked then (if Language.Current() == "ru-ru" then "Занята" else "In use") else "")
                elseif item and item.itemId and type(item.quantity) == "number" then tostring(item.quantity) else ""
            if badge and badge.Text ~= badgeValue then
                badge.Text = badgeValue
                layoutBadge()
            end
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
