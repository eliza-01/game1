-- Overhead HP view: no combat state or damage calculation; style is client-only.
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local IconView = require(script.Parent:WaitForChild("MonsterIconView"))
local Rarity = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("monster"):WaitForChild("MonsterRarity"))
local HealthBarView = {}
local TWEEN = TweenInfo.new(0.23, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function corner(parent: Instance): UICorner
    local item = Instance.new("UICorner")
    item.CornerRadius = UDim.new(1, 0)
    item.Parent = parent
    return item
end

local function color(hex: string): Color3
    if type(hex) ~= "string" or #hex ~= 7 then return Color3.new(1, 1, 1) end
    return Color3.fromRGB(tonumber(hex:sub(2, 3), 16) or 255,
        tonumber(hex:sub(4, 5), 16) or 255, tonumber(hex:sub(6, 7), 16) or 255)
end

local function healthColor(ratio: number, palette: {[string]: string}): Color3
    if ratio <= 0.30 then return color(palette.red) end
    if ratio <= 0.65 then return color(palette.yellow) end
    return color(palette.green)
end

-- Positioned from actual visual geometry, never the hidden RootCollider height.
local function visualTopOffset(model: Model, anchor: BasePart): number
    local top = anchor.Position.Y + anchor.Size.Y * 0.5
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") and part.Transparency < 1
            and part ~= anchor and part.Name ~= "HumanoidRootPart" then
            local half = part.Size * 0.5
            local frame = part.CFrame
            local extent = math.abs(frame.RightVector.Y) * half.X
                + math.abs(frame.UpVector.Y) * half.Y
                + math.abs(frame.LookVector.Y) * half.Z
            top = math.max(top, frame.Position.Y + extent)
        end
    end
    return math.max(anchor.Size.Y / 2 + 1, top - anchor.Position.Y + 0.7)
end

local function rawDisplayName(model: Model, monster: boolean): string
    if monster then
        local english = model:GetAttribute("MonsterNameEn")
        local russian = model:GetAttribute("MonsterNameRu")
        if type(english) == "string" and english ~= "" then
            return if Language.Current() == "ru-ru" and type(russian) == "string" and russian ~= "" then russian else english
        end
        local testName=model:GetAttribute("MonsterDisplayName")
        if model:GetAttribute("Game1GameplayTestOwner")~=nil and type(testName)=="string" and testName~="" then return testName end
        local slug = model:GetAttribute("NpcSlug") or model:GetAttribute("MonsterSlug")
        if typeof(slug) == "string" and Language.Has("actors." .. slug) then
            return Language.Translate("actors." .. slug)
        end
    end
    local text = if monster then tostring(model:GetAttribute("NpcDisplayName")
        or model:GetAttribute("MonsterDisplayName")
        or model:GetAttribute("NpcSlug")
        or model:GetAttribute("MonsterSlug") or model.Name):gsub("_", " ")
        else tostring(model:GetAttribute("CharacterDisplayName") or model.Name)
    -- English monster slugs/names are always title-cased, including multiword names.
    if monster then
        return (text:gsub("(%a)([%w']*)", function(first, tail)
            return first:upper() .. tail:lower()
        end))
    end
    return text
end

local NpcDisplayNameFormatter = require(script.Parent:WaitForChild("NpcDisplayNameFormatter"))
local function displayName(model: Model, monster: boolean): string
    local personalName = model:GetAttribute("NpcDisplayName")
    local nameKey = model:GetAttribute("NpcDisplayNameKey")
    if type(nameKey) == "string" and Language.Has(nameKey) then return Language.Translate(nameKey) end
    local actorKey = model:GetAttribute("NpcActorNameKey")
    if type(actorKey) == "string" and Language.Has(actorKey) then return Language.Translate(actorKey) end
    if model:GetAttribute("NpcDefinitionId") ~= nil and type(personalName) == "string" and personalName ~= "" then
        return personalName -- explicit name, no slug formatter or digit stripping
    end
    local text = rawDisplayName(model, monster)
    if model:GetAttribute("Game1NpcRuntime") == true or model:GetAttribute("NpcSlug") ~= nil then
        return NpcDisplayNameFormatter.Format(text)
    end
    return text
end

function HealthBarView.Create(): any
    local model, anchor, currentStyle
    local monster, layout, nameText, level
    local npcTitle: TextLabel? = nil
    local npcTitleHeight = 0
    local generation = 0
    local maxDistanceOverride = nil

    local gui = Instance.new("BillboardGui")
    gui.Name = "Game1OverheadHP"
    gui.AlwaysOnTop = true
    gui.LightInfluence = 0
    gui.MaxDistance = 260
    gui.Enabled = false
    local titleLine = Instance.new("Frame")
    titleLine.Name = "TitleLine"
    titleLine.BackgroundTransparency = 1
    titleLine.Parent = gui
    local rowLayout = Instance.new("UIListLayout")
    rowLayout.FillDirection = Enum.FillDirection.Horizontal
    rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
    rowLayout.Padding = UDim.new(0, 0)
    rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
    rowLayout.Parent = titleLine

    local number = Instance.new("TextLabel")
    number.Name = "Level"
    number.LayoutOrder = 3
    number.BackgroundTransparency = 1
    number.Font = Enum.Font.GothamBold
    number.Text = ""
    number.TextColor3 = Color3.fromRGB(255, 177, 49)
    number.TextStrokeTransparency = 0
    number.TextStrokeColor3 = Color3.new(0, 0, 0)
    number.Visible = false
    number.AutoLocalize = false
    number:SetAttribute("Game1ManualLocale", true)
    number.Parent = titleLine

    local title = Instance.new("TextLabel")
    title.Name = "Caption"
    title.LayoutOrder = 1
    title.Text = ""
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(250, 250, 251)
    title.BackgroundTransparency = 1
    title.TextStrokeColor3 = Color3.new(0, 0, 0)
    title.TextStrokeTransparency = 0
    title.AutoLocalize = false
    title:SetAttribute("Game1ManualLocale", true)
    title.Parent = titleLine
    local star = Instance.new("TextLabel")
    star.Name = "AggressiveMark"; star.LayoutOrder = 2
    star.BackgroundTransparency = 1; star.Font = Enum.Font.GothamBold
    star.Text = "*"; star.TextColor3 = Rarity.NormalColor
    star.TextStrokeTransparency = 0; star.TextStrokeColor3 = Color3.new(0,0,0)
    star.AutoLocalize = false
    star:SetAttribute("Game1ManualLocale", true)
    star.Parent = titleLine

    local debugLine = Instance.new("TextLabel")
    debugLine.Name = "TestStats"
    debugLine.BackgroundTransparency = 1
    debugLine.TextColor3 = Color3.fromRGB(205, 213, 225)
    debugLine.TextStrokeTransparency = 0.25
    debugLine.Font = Enum.Font.Gotham
    debugLine.TextSize = 12
    debugLine.Visible = false
    debugLine.AutoLocalize = false
    debugLine:SetAttribute("Game1ManualLocale", true)
    debugLine.Parent = gui

    local plate = Instance.new("Frame")
    plate.Name = "Plate"
    plate.AnchorPoint = Vector2.new(0.5, 0)
    plate.BorderSizePixel = 0
    plate.BackgroundColor3 = Color3.fromRGB(9, 10, 13)
    plate.Parent = gui
    corner(plate)
    local border = Instance.new("UIStroke")
    border.Name = "Outline"
    border.Color = Color3.fromRGB(0, 0, 0)
    border.Parent = plate

    local track = Instance.new("Frame")
    track.Name = "Track"
    track.BackgroundColor3 = Color3.fromRGB(45, 33, 38)
    track.BorderSizePixel = 0
    track.ClipsDescendants = true
    track.Parent = plate
    corner(track)

    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.Size = UDim2.fromScale(1, 1)
    fill.BorderSizePixel = 0
    fill.Parent = track
    corner(fill)
    local gradient = Instance.new("UIGradient")
    gradient.Rotation = 90
    gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(222, 222, 222))
    gradient.Parent = fill

    local connections: {RBXScriptConnection} = {}
    local tween: Tween? = nil
    local first = true
    local showNameRequested = false
    local showHpRequested = false
    local portrait: Frame? = nil
    local portraitStroke: UIStroke? = nil
    local showPortrait = false
    local function usesPortrait(): boolean
        local zone = tonumber(model:GetAttribute("GameplayTestZone"))
        return model:GetAttribute("Game1MonsterRuntime") == true
            and (model:GetAttribute("GameplayTestKind") == "group" or (zone ~= nil and zone <= 6))
    end
    local hasPortrait = false
    local portraitHeight = 0
    local baseOffset = 0
    local lastRatio, lastColor

    local function update()
        if not model then return end
        local maxHP = math.max(0, tonumber(model:GetAttribute("MaxHP")) or 0)
        local hp = math.clamp(tonumber(model:GetAttribute("HP")) or 0, 0, maxHP)
        local ratio = if maxHP > 0 then hp / maxHP else 0
        local goal = {Size = UDim2.fromScale(ratio, 1), BackgroundColor3 = healthColor(ratio, currentStyle.colors)}
        if ratio == lastRatio and goal.BackgroundColor3 == lastColor then return end
        lastRatio, lastColor = ratio, goal.BackgroundColor3
        if tween then tween:Cancel(); tween:Destroy(); tween = nil end
        if first then
            fill.Size = goal.Size
            fill.BackgroundColor3 = goal.BackgroundColor3
            first = false
        else
            tween = TweenService:Create(fill, TWEEN, goal)
            tween:Play()
        end
    end

    local function applySegments()
        local visibleName = showNameRequested
        local visibleHP = showHpRequested and currentStyle[layout].enabled == true
        local enabled = visibleName or visibleHP or showPortrait
        if gui.Enabled ~= enabled then gui.Enabled = enabled end
        if titleLine.Visible ~= visibleName then titleLine.Visible = visibleName end
        if npcTitle then npcTitle.Visible = visibleName and npcTitleHeight > 0 end
        if plate.Visible ~= visibleHP then plate.Visible = visibleHP end
        debugLine.Visible = hasPortrait and visibleName
    end

    local view = {}
    -- Recalculate visual bounds after the spawn fade (all visual parts are
    -- temporarily Transparency=1 when the first BillboardGui is created).
    -- The expensive bounds walk runs once at spawn completion, not at 10 Hz.
    function view.RefreshVisualOffset()
        baseOffset = visualTopOffset(model, anchor)
        gui.StudsOffsetWorldSpace = Vector3.new(0, baseOffset + currentStyle[layout].offsetStuds + (if hasPortrait then 1 else 0), 0)
    end
    function view.IsAttached(expectedParent: PlayerGui?): boolean
        return expectedParent ~= nil and gui.Parent == expectedParent
            and gui.Adornee == anchor and anchor.Parent == model
    end
    function view.ApplyStyle(settings: {[string]: any})
        if not model then return end
        currentStyle = settings
        local personalName = model:GetAttribute("NpcDisplayName")
        local hasPersonalName = model:GetAttribute("NpcDefinitionId") ~= nil and type(personalName) == "string" and personalName ~= ""
        nameText = if hasPersonalName then displayName(model, monster) else Language.FromSource(displayName(model, monster))
        title.Text = nameText
        level = if monster then tonumber(model:GetAttribute("Level")) else nil
        number.Visible = monster and level ~= nil and level > 0
        number.Text = if number.Visible then (if Language.Current() == "ru-ru" then "Ур." else "Lv.") .. tostring(math.floor(level or 0)) else ""
        local isMonster = model:GetAttribute("Game1MonsterRuntime") == true
            and model:GetAttribute("Game1NpcRuntime") ~= true and model:GetAttribute("NpcSlug") == nil
        local rarityColor = if isMonster then Rarity.StarColor(model:GetAttribute("MonsterRarity")) else nil
        star.TextColor3 = rarityColor or Rarity.NormalColor
        star.Visible = isMonster and (model:GetAttribute("MonsterAggressive") == true or (number.Visible and rarityColor ~= nil))
        local spec = settings[layout]
        local width, height = spec.width, spec.height
        local titleSize = spec.nameSize
        local levelSize = (monster and titleSize) or spec.levelSize
        local lineHeight = math.max(titleSize, levelSize) + 5
        local function measure(text: string, size: number): number
            return math.ceil(TextService:GetTextSize(text, size, Enum.Font.GothamBold, Vector2.new(2000,100)).X)
        end
        local nameWidth = measure(nameText, titleSize)
        local starWidth = if star.Visible then measure("*", titleSize) else 0
        local levelWidth = if number.Visible then measure(number.Text, levelSize) + 5 else 0
        local lineWidth = math.max(width + 28, nameWidth + starWidth + levelWidth + 6)
        local role = model:GetAttribute("NpcTitle")
        npcTitleHeight = 0
        if model:GetAttribute("NpcDefinitionId") ~= nil and type(role) == "string" and role ~= "" then
            if not npcTitle then
                npcTitle = title:Clone()
                npcTitle.Name = "NpcTitle"
                npcTitle.TextColor3 = Color3.fromRGB(228, 194, 115)
                npcTitle.Parent = gui
            end
            npcTitle.Text = role
            npcTitle.TextSize = math.max(10, titleSize - 2)
            npcTitleHeight = npcTitle.TextSize + 4
            lineWidth = math.max(lineWidth, measure(role, npcTitle.TextSize) + 6)
            npcTitle.Position = UDim2.fromOffset(0, portraitHeight)
            npcTitle.Size = UDim2.fromOffset(lineWidth, npcTitleHeight)
        end
        local statsHeight = if hasPortrait then 17 else 0
        if hasPortrait then
            debugLine.Text = string.format("%s · %d HP · %d ATK%s",
                tostring(model:GetAttribute("MonsterCombatType") or ""),
                tonumber(model:GetAttribute("MaxHP")) or 0, tonumber(model:GetAttribute("Damage")) or 0,
                if model:GetAttribute("GameplayTestVisualPlaceholder") then " · proxy" else "")
        end
        gui.Size = UDim2.fromOffset(lineWidth, lineHeight + height + 13 + portraitHeight + statsHeight + npcTitleHeight)
        -- A generous camera-distance cap avoids clipping a monster whose root
        -- is within the actual player-centered radius in third-person view.
        if monster then
            gui.MaxDistance = if hasPortrait then 800 else math.max(260, (tonumber(spec.maxDistanceStuds) or 100) + 80)
        end
        if maxDistanceOverride then gui.MaxDistance = maxDistanceOverride end
        gui.StudsOffsetWorldSpace = Vector3.new(0, baseOffset + spec.offsetStuds + (if hasPortrait then 1 else 0), 0)
        titleLine.Position = UDim2.fromOffset(0, portraitHeight + npcTitleHeight)
        titleLine.Size = UDim2.fromOffset(lineWidth, lineHeight)
        title.TextSize = titleSize
        title.Size = UDim2.fromOffset(nameWidth, lineHeight)
        star.TextSize = titleSize; star.Size = UDim2.fromOffset(starWidth, lineHeight)
        number.TextSize = levelSize
        number.Size = UDim2.fromOffset(levelWidth, lineHeight)
        number.TextXAlignment = Enum.TextXAlignment.Right
        plate.Size = UDim2.fromOffset(width, height)
        debugLine.Position = UDim2.fromOffset(0, portraitHeight + npcTitleHeight + lineHeight)
        debugLine.Size = UDim2.fromOffset(lineWidth, statsHeight)
        plate.Position = UDim2.new(0.5, 0, 0, portraitHeight + npcTitleHeight + lineHeight + statsHeight + 2)
        border.Thickness = spec.border
        local pad = math.min(3, math.max(1, math.floor(height / 7)))
        track.Position = UDim2.fromOffset(pad, pad)
        track.Size = UDim2.new(1, -pad * 2, 1, -pad * 2)
        update()
        applySegments()
    end
    -- For NPCs the name can remain visible while the HP bar stays hidden.
    -- Existing player/monster callers retain SetVisible, which toggles both.
    function view.SetMaxDistance(distance: number)
        maxDistanceOverride = math.max(260, distance)
        gui.MaxDistance = maxDistanceOverride
    end
    function view.SetSegments(showName: boolean, showHP: boolean)
        -- Compare actual GUI properties even if the policy did not change:
        -- a Studio reset or another presentation controller may have hidden it.
        showNameRequested = showName and (hasPortrait or model:GetAttribute("Game1GameplayTestOwner") == nil)
        showHpRequested = showHP
        applySegments()
    end
    function view.SetIcon(visible: boolean, playerLevel: number)
        if not hasPortrait then return end
        if visible and not portrait then portrait, portraitStroke = IconView.Create(gui, model) end
        if not visible and portrait then portrait:Destroy(); portrait = nil; portraitStroke = nil end
        if portraitStroke then
            local delta = (tonumber(model:GetAttribute("Level")) or playerLevel) - playerLevel
            portraitStroke.Color = IconView.DangerColor(delta)
        end
        if showPortrait ~= visible then showPortrait = visible; applySegments() end
    end
    function view.SetVisible(value: boolean)
        view.SetSegments(value and currentStyle[layout].enabled == true,
            value and currentStyle[layout].enabled == true)
    end
    function view.Unbind()
        generation += 1
        for _, connection in ipairs(connections) do connection:Disconnect() end
        table.clear(connections)
        if tween then tween:Cancel(); tween:Destroy(); tween = nil end
        if portrait then portrait:Destroy(); portrait = nil; portraitStroke = nil end
        model, anchor, currentStyle = nil, nil, nil
        monster, layout, nameText, level = nil, nil, nil, nil
        hasPortrait, showPortrait, showNameRequested, showHpRequested = false, false, false, false
        portraitHeight, baseOffset, maxDistanceOverride = 0, 0, nil
        first, lastRatio, lastColor = true, nil, nil
        gui.Enabled = false
        gui.Adornee = nil
        gui.Parent = nil
        gui.Active = false
        gui:SetAttribute("WorldInputPassthrough", nil)
        gui.MaxDistance = 260
        gui.StudsOffsetWorldSpace = Vector3.zero
        title.Text, number.Text, debugLine.Text = "", "", ""
        npcTitleHeight = 0
        if npcTitle then npcTitle.Text = ""; npcTitle.Visible = false end
        titleLine.Visible, number.Visible, star.Visible, debugLine.Visible, plate.Visible = false, false, false, false, false
        star.TextColor3 = Rarity.NormalColor
        fill.Size = UDim2.fromScale(0, 1)
        fill.BackgroundColor3 = Color3.new(1, 1, 1)
    end
    function view.Destroy()
        -- Destroy can also retire an externally removed/destroyed BillboardGui.
        generation += 1
        for _, connection in ipairs(connections) do connection:Disconnect() end
        table.clear(connections)
        if tween then tween:Cancel(); tween:Destroy(); tween = nil end
        model, anchor, currentStyle = nil, nil, nil
        portrait, portraitStroke = nil, nil
        gui:Destroy()
    end
    function view.Bind(parent: PlayerGui, target: Model, root: BasePart, style: {[string]: any})
        assert(model == nil, "overhead view already bound")
        generation += 1
        local token = generation
        model, anchor, currentStyle = target, root, style
        monster = model:GetAttribute("Game1NpcRuntime") == true or model:GetAttribute("NpcSlug") ~= nil
            or model:GetAttribute("Game1MonsterRuntime") == true or model:GetAttribute("MonsterSlug") ~= nil
        layout = if monster then "monster" else "self"
        hasPortrait = usesPortrait()
        portraitHeight = if hasPortrait then 46 else 0
        baseOffset = visualTopOffset(model, anchor)
        gui.Adornee = anchor
        gui.Enabled = false
        gui.Active = false
        if model:GetAttribute("Game1MonsterRuntime") == true then
            gui:SetAttribute("WorldInputPassthrough", true)
        end
        -- Each lease owns its callbacks; already queued signals cannot touch a new owner.
        local function connect(signal, callback)
            table.insert(connections, signal:Connect(function()
                if generation == token then callback() end
            end))
        end
        local function refreshPortrait()
            hasPortrait = usesPortrait()
            portraitHeight = if hasPortrait then 46 else 0
            if portrait then portrait:Destroy(); portrait = nil; portraitStroke = nil end
            showPortrait = false
            view.ApplyStyle(currentStyle)
        end
        view.ApplyStyle(style)
        connect(Language.Changed, function() view.ApplyStyle(currentStyle) end)
        for _, attribute in ipairs({"GameplayTestZone", "GameplayTestKind", "MonsterDisplayName", "MonsterNameEn"}) do
            connect(model:GetAttributeChangedSignal(attribute), refreshPortrait)
        end
        for _, attribute in ipairs({"Level", "MonsterAggressive", "MonsterRarity", "MonsterNameRu", "NpcDisplayName", "NpcDisplayNameKey", "NpcActorNameKey", "CharacterDisplayName"}) do
            connect(model:GetAttributeChangedSignal(attribute), function() view.ApplyStyle(currentStyle) end)
        end
        if model:GetAttribute("Game1NpcRuntime") == true or model:GetAttribute("NpcSlug") ~= nil then
            for _, attribute in ipairs({"NpcTitle", "NpcDefinitionId"}) do
                connect(model:GetAttributeChangedSignal(attribute), function() view.ApplyStyle(currentStyle) end)
            end
        end
        connect(model:GetAttributeChangedSignal("HP"), update)
        connect(model:GetAttributeChangedSignal("MaxHP"), function() view.ApplyStyle(currentStyle) end)
        if model:GetAttribute("Game1MonsterRuntime") == true then
            connect(model:GetAttributeChangedSignal("MonsterSpawning"), function()
                if model:GetAttribute("MonsterSpawning") == false then view.RefreshVisualOffset() end
            end)
        end
        gui.Parent = parent
    end
    return view
end

return table.freeze(HealthBarView)
