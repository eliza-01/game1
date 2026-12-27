-- Inventory, action shortcuts and committed equipment presentation.
local View = {}
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Items=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("items")
local Catalog=require(Items:WaitForChild("ItemCatalog"))
local Rarity=require(Items:WaitForChild("ItemRarity"))
local ItemGrade=require(Items:WaitForChild("ItemGrade"))
local Bindings=require(script.Parent:WaitForChild("HotbarBindings"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Panel = require(script.Parent:WaitForChild("InventoryPanel"))
local MobileMenu = require(script.Parent:WaitForChild("MobileNavigationMenu"))
local KeyList = require(script.Parent:WaitForChild("InventoryKeyList"))
local SocialList = require(script.Parent:WaitForChild("InventorySocialList"))
local SlotVisual = require(script.Parent:WaitForChild("InventorySlotVisual"))
local Popup = require(script.Parent:WaitForChild("InventoryItemPopup"))
local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileHudLayout"))
local Controls = require(script.Parent.Parent:WaitForChild("HudControlView"))
local GAP = 4
local MIN_HOTBAR_SLOT = 24
local MAX_HOTBAR_SLOT = 48
local ITEM_PLACEHOLDER = Color3.fromRGB(0, 0, 0)
local RED = Color3.fromRGB(164, 37, 39)
local WHITE = Color3.fromRGB(247, 241, 238)
local BORDER = Color3.fromRGB(100, 103, 111)
local SELECTED = Color3.fromRGB(225, 190, 110)
local INVENTORY_CONTENT_LAYER = 30
local ASSIGNMENT_LAYER = 37
local ITEM_POPUP_LAYER = 44
local RARITY_STROKE_PX=2
local SLOT_THEME = table.freeze({Empty = Panel.CollectionStyle.Fill, FillTransparency = Panel.CollectionStyle.Transparency,
    Unillustrated = ITEM_PLACEHOLDER, Legacy = RED,
    Ink = WHITE, Border = BORDER, Badge = Panel.AccentStyle,
    EquipmentFill = Panel.EquipmentStyle.Fill, EquipmentCornerPx = Panel.EquipmentStyle.CornerPx})
local RIMLESS_SLOT_THEME = table.clone(SLOT_THEME)
RIMLESS_SLOT_THEME.Border = nil
table.freeze(RIMLESS_SLOT_THEME)

local function frame(parent, name, z)
    local object = Instance.new("Frame")
    object.Name = name
    object.BorderSizePixel = 0
    object.BackgroundTransparency = 1
    object.ZIndex = z
    object.Parent = parent
    return object
end

local function stylePageControl(button, enabled)
    button.BackgroundTransparency = if enabled then 0 else .45
    button.TextTransparency = if enabled then 0 else .6
    button.Active, button.Interactable, button.AutoButtonColor = enabled, enabled, enabled
end

local function createHandHint(gui, button)
    local mark = Instance.new("TextLabel")
    mark.Name = "LeftHandLocked"
    mark.AutoLocalize = false
    mark.Size = UDim2.fromScale(1,1)
    mark.BackgroundTransparency = 1
    mark.Text = "?"
    mark.TextColor3 = WHITE
    mark.TextTransparency = .5
    mark.TextSize = 34
    mark.Font = Enum.Font.GothamBold
    mark.Active, mark.Interactable, mark.Selectable = false, false, false
    mark.ZIndex = button.ZIndex + 3
    mark.Parent = button

    -- Screen-space lettering stays legible when the inventory UIScale shrinks.
    local hint = Instance.new("TextLabel")
    hint.Name = "LeftHandSkillHint"
    hint.AutoLocalize = false
    hint.Size = UDim2.fromOffset(168,32)
    hint.BackgroundColor3 = Panel.AccentStyle.Text
    hint.TextColor3 = Panel.AccentStyle.Background
    hint.BorderSizePixel = 0
    hint.Font = Enum.Font.GothamBold
    hint.TextSize = 14
    hint.Active, hint.Interactable, hint.Selectable = false, false, false
    hint:SetAttribute("WorldInputPassthrough",true)
    hint.ZIndex = 43
    hint.Visible = false
    hint.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,6)
    corner.Parent = hint

    local active, hovered, flash = false, false, nil
    local function layout()
        local origin, pos, size = gui.AbsolutePosition, button.AbsolutePosition, button.AbsoluteSize
        if not origin or not pos or not size then return end
        local viewport = gui.AbsoluteSize
        local width, height, margin = math.min(168,math.max(1,viewport.X-8)),32,4
        local x = pos.X-origin.X+(size.X-width)/2
        local above = pos.Y-origin.Y-height-margin
        local y = if above>=margin then above else pos.Y-origin.Y+size.Y+margin
        hint.Size = UDim2.fromOffset(width,height)
        hint.Position = UDim2.fromOffset(math.clamp(x,margin,math.max(margin,viewport.X-width-margin)),
            math.clamp(y,margin,math.max(margin,viewport.Y-height-margin)))
    end
    local function update()
        hint.Visible = active and (hovered or flash~=nil)
        if hint.Visible then layout() end
    end
    local function reset()
        hovered, flash = false, nil
        update()
    end
    local function relocalize()
        hint.Text = if Language.Current()=="ru-ru" then "Умение не изучено" else "Skill not learned"
    end
    relocalize()
    return {
        Render = function(empty, open)
            mark.Visible, active = empty, empty and open
            if not active then reset() end
        end,
        SetOpen = function(open)
            active = open and mark.Visible
            if not active then reset() end
        end,
        SetHover = function(value) hovered=active and value; update() end,
        Flash = function()
            if not active then return end
            local token = {}
            flash = token
            update()
            task.delay(2.2,function() if flash==token then flash=nil; update() end end)
        end,
        Reset = reset, Update = update, Relocalize = relocalize,
    }
end

function View.Create(wallet, plate, config, shortcutsEnabled, owned, sessionOwned, keyLabels, initialTouch)
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1DevInventory"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
    gui.DisplayOrder = 21
    gui.Enabled = false
    gui.Parent = wallet.Parent
    local panel = Panel.Create(gui,config)
    local library = Panel.CreateActionLibrary(gui)
    local activeTab = "all"
    local popup = Popup.Create(gui,Panel.ButtonStyle,panel.Root)
    local hands, handVisuals = {}, {}
    for i, hand in ipairs({"left", "right"}) do
        local visual = SlotVisual.Create(panel.Hands, "Weapon_"..hand, 3, SLOT_THEME, config.StubLetters, nil, if hand == "left" then "GearLeftHand" else "GearRightHand")
        hands[hand], handVisuals[hand] = visual.Button, visual
        visual.Button.Size = UDim2.fromOffset(Panel.SlotSize,Panel.SlotSize)
        visual.Button.Position = UDim2.fromOffset(panel.HandX+(i-1)*(Panel.SlotSize+9),0)
    end
    local armorVisual=SlotVisual.Create(panel.ArmorSlot,"ArmorItem",4,SLOT_THEME,config.StubLetters,nil,"GearUpper")
    armorVisual.Button.Size=UDim2.fromScale(1,1)
    armorVisual.Button.Position=UDim2.fromOffset(0,0)
    panel.ArmorSlotIcon.Visible=false
    panel.ArmorSlot.BackgroundTransparency=1
    panel.ArmorSlot:FindFirstChildOfClass("UIStroke").Enabled=false
    hands.armor=armorVisual.Button
    local handHint = createHandHint(gui,hands.left)
    local grid = panel.Grid
    local itemGrid = Instance.new("Frame")
    itemGrid.Name = "ItemGrid"
    itemGrid.Size = UDim2.fromScale(1,1)
    itemGrid.BackgroundTransparency = 1
    itemGrid.BorderSizePixel = 0
    itemGrid.ZIndex = grid.ZIndex
    itemGrid.Parent = grid
    local pagination = Instance.new("Frame")
    pagination.Name = "InventoryPages"
    pagination.BackgroundTransparency = 1
    pagination.Size = UDim2.fromOffset(150,28)
    pagination.ZIndex = 4
    pagination.Parent = panel.Root
    local function pageControl(name, x, text)
        local button = Instance.new("TextButton")
        button.Name = name
        button.Position = UDim2.fromOffset(x,0)
        button.Size = UDim2.fromOffset(44,28)
        button.BackgroundColor3 = Panel.ButtonStyle.Fill
        button.BackgroundTransparency = 0
        button.BorderSizePixel = 0
        button.TextColor3 = Panel.ButtonStyle.Accent
        button.Font = Enum.Font.GothamBold
        button.TextSize = 20
        button.Text = text
        button.ZIndex = 5
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0,6)
        corner.Parent = button
        button.Parent = pagination
        return button
    end
    local previousPage = pageControl("Previous",0,"‹")
    local nextPage = pageControl("Next",106,"›")
    local pageLabel = Instance.new("TextLabel")
    pageLabel.BackgroundTransparency = 1
    pageLabel.Position = UDim2.fromOffset(44,0)
    pageLabel.Size = UDim2.fromOffset(62,28)
    pageLabel.TextColor3 = Panel.AccentStyle.Background
    pageLabel.Font = Enum.Font.GothamBold
    pageLabel.TextSize = 15
    pageLabel.ZIndex = 5
    pageLabel.Parent = pagination
    local keyList = KeyList.Create(grid,Panel.CollectionStyle)
    local function newBookSlot(parent, name)
        return SlotVisual.Create(parent, name, 4, RIMLESS_SLOT_THEME, config.StubLetters)
    end
    local socialGrid = frame(grid, "SocialList", 3)
    socialGrid.Size = UDim2.fromScale(1,1)
    socialGrid.Visible = false
    local socialList = SocialList.Create(socialGrid, newBookSlot)
    local skillGrid = frame(grid, "SkillGrid", 3)
    skillGrid.Size = UDim2.fromScale(1,1)
    skillGrid.Visible = false
    local skillStatus = Instance.new("TextLabel")
    skillStatus.Name = "SkillStatus"
    skillStatus.BackgroundTransparency = 1
    skillStatus.Size = UDim2.new(1,0,0,32)
    skillStatus.TextColor3 = WHITE
    skillStatus.TextSize = 14
    skillStatus.ZIndex = 5
    skillStatus.Parent = skillGrid
    local skillButtons, skillVisuals, skillRows = {}, {}, {}
    for i = 1, config.InventorySlots do
        local visual = newBookSlot(skillGrid, "Skill"..i)
        skillButtons[i], skillVisuals[i] = visual.Button, visual
    end
    local bar = frame(gui, "Hotbar", 2)
    bar.Visible = shortcutsEnabled
    -- Place only the four hitbox objects in the safe-inset GUI. A transparent
    -- full-screen Frame is still a native hit result and blocks world gestures.
    local dockVisible=false
    local actionButtons,actionVisuals={},{}
    for i=1,MobileLayout.ActionShortcutSlots do
        local visual=SlotVisual.Create(gui,"ActionShortcut"..i,48,RIMLESS_SLOT_THEME,config.StubLetters,"")
        local button=visual.Button
        button.AnchorPoint=Vector2.new(1,1)
        button.Visible=false
        button:FindFirstChildOfClass("UICorner").CornerRadius=UDim.new(.5,0)
        actionButtons[i],actionVisuals[i]=button,visual
    end
    local skillFeedback = Instance.new("TextLabel")
    skillFeedback.Name = "SkillFeedback"
    skillFeedback.AnchorPoint = Vector2.new(.5,1)
    skillFeedback.Position = UDim2.new(.5,0,0,-6)
    skillFeedback.Size = UDim2.fromOffset(220,28)
    skillFeedback.BackgroundColor3 = Color3.fromRGB(35,47,55)
    skillFeedback.TextColor3 = WHITE
    skillFeedback.Font = Enum.Font.GothamBold
    skillFeedback.TextSize = 14
    skillFeedback.Visible = false
    skillFeedback.ZIndex = 5
    skillFeedback.Parent = bar
    local pageButton = Instance.new("TextButton")
    pageButton.Name = "HotbarPage"
    pageButton.AnchorPoint = Vector2.new(1, 0.5)
    pageButton.Position = UDim2.new(0, -GAP, 0.5, 0)
    pageButton.BackgroundTransparency = 1
    pageButton.AutoButtonColor = false
    pageButton.Text = ""
    pageButton.Visible = shortcutsEnabled
    pageButton.ZIndex = 3
    pageButton.Parent = bar
    Controls.Apply(pageButton,"HotbarPage",{frame=false,iconScale=1,color=Panel.AccentStyle.Background})
    bar.AnchorPoint = Vector2.new(0.5, 1)
    bar.Position = UDim2.new(0.5, 0, 1, -14)
    local inventory, hotbar = {}, {}
    local inventoryVisuals, hotbarVisuals = {}, {}
    for i = 1, config.InventorySlots do
        local visual = SlotVisual.Create(itemGrid, "Item" .. i, 3, SLOT_THEME, config.StubLetters)
        visual.Stroke.Enabled = false
        inventory[i], inventoryVisuals[i] = visual.Button, visual
    end
    local defaultGridStrokePosition=inventoryVisuals[1].Stroke.BorderStrokePosition
    if shortcutsEnabled then
        for i = 1, config.HotbarSlots do
            local visual = SlotVisual.Create(bar, "Shortcut" .. i, 3, RIMLESS_SLOT_THEME, config.StubLetters, keyLabels[i] or "")
            hotbar[i], hotbarVisuals[i] = visual.Button, visual
        end
    end
    local dragVisual = SlotVisual.Create(gui,"DragGhost",20,SLOT_THEME,config.StubLetters,nil,false,true)
    local ghost = dragVisual.Button
    ghost.AnchorPoint = Vector2.new(.5,.5)
    ghost.Visible = false
    local function raiseLayer(root, offset)
        if root:IsA("GuiObject") then root.ZIndex += offset end
        for _, child in ipairs(root:GetDescendants()) do
            if child:IsA("GuiObject") then child.ZIndex += offset end
        end
    end
    -- Modal assignment layers are still the original, selectable controls.
    -- The inspection popup and drag ghost remain above both shortcut banks.
    raiseLayer(panel.Root,INVENTORY_CONTENT_LAYER)
    raiseLayer(popup.Root,ITEM_POPUP_LAYER)
    raiseLayer(ghost,40)

    local menu=MobileMenu.Create(gui,panel,raiseLayer)
    local view = {MenuToggle=menu.Toggle,MenuOverlay=menu.Overlay,DebugToggle=menu.DebugToggle,TriggerDebug=menu.TriggerDebug,SetMenuOpen=function(value)
            menu.SetOpen(value)
            if value then gui.DisplayOrder=1000 elseif not panel.Root.Visible and not library.Root.Visible then gui.DisplayOrder=21 end
        end,Gui = gui, Toggle = panel.Toggle, Close = panel.Close, QuestButtons = panel.QuestButtons, LibraryToggles = panel.LibraryToggles,
        LibraryClose = library.Close, PageButton = pageButton, SocialButtons = socialList.Buttons, SocialRows = socialList.Rows, SkillButtons = skillButtons, SkillRows = skillRows, Inventory = inventory, Hotbar = hotbar, ActionDock = actionButtons,
        Hands = hands, PopupRoot = popup.Root, PopupClose = popup.Close, PopupUse = popup.Use, PopupUpgrade = popup.Upgrade,
        RenderStats = panel.RenderStats, StatAttributes = Panel.StatAttributes}
    local ownedStatus = "ready"
    local skillCooldowns, skillDurations = {}, {}
    local hotbarSkills, bookSkills, dockSkills = {}, {}, {}
    local cooldownTickPending = false

    local function trackSkill(slots, visual, row)
        local id = if row then row.skillId else nil
        if id ~= slots[visual] then
            if slots[visual] then visual.SetCooldown(0, 0) end
            slots[visual] = id
        end
    end

    local function paintCooldowns(slots, now)
        local active = false
        for visual, id in pairs(slots) do
            local deadline, duration = skillCooldowns[id], skillDurations[id]
            local remaining = if now and type(deadline) == "number" and deadline < math.huge
                then deadline - now else 0
            if remaining > 0 and duration then
                visual.SetCooldown(remaining, duration)
                active = true
            else
                visual.SetCooldown(0, 0)
            end
        end
        return active
    end

    local function drawCooldowns()
        if not gui.Parent then return end
        local now = if gui.Enabled and next(skillCooldowns) then workspace:GetServerTimeNow() else nil
        local activeHotbar = paintCooldowns(hotbarSkills, now)
        local activeBook = paintCooldowns(bookSkills, if (panel.Root.Visible or library.Root.Visible) and skillGrid.Visible then now else nil)
        local activeDock = paintCooldowns(dockSkills, if dockVisible then now else nil)
        if (activeHotbar or activeBook or activeDock) and not cooldownTickPending then
            cooldownTickPending = true
            task.delay(1/30, function()
                cooldownTickPending = false
                drawCooldowns()
            end)
        end
    end

    local skillFeedbackGeneration = 0
    function view.SetSkillState(state)
        skillFeedbackGeneration += 1
        local generation = skillFeedbackGeneration
        skillCooldowns = state.cooldowns or {}
        drawCooldowns()
        if state.reason then
            local russian=Language.Current()=="ru-ru"
            local reasons={casting={"Already casting","Уже идёт подготовка"},cooldown={"Skill is recharging","Умение восстанавливается"},
                    character_unavailable={"Character unavailable","Персонаж недоступен"},skill_unavailable={"Skill unavailable","Умение недоступно"},
                    destination_unavailable={"Destination unavailable","Точка недоступна"},destination_ambiguous={"Destination is ambiguous","Неоднозначная точка"},
                    destination_blocked={"Destination is blocked","Точка занята"},stunned={"Interrupted by stun","Оглушение прервало заклинание"},busy={"Wait a moment","Подожди немного"}}
            local message=reasons[state.reason] or {"Skill unavailable","Умение недоступно"}
            skillFeedback.Text=message[if russian then 2 else 1]
            skillFeedback.Visible=true
            task.delay(3,function() if generation==skillFeedbackGeneration and gui.Parent then skillFeedback.Visible=false end end)
        else
            skillFeedback.Visible=false
        end
    end
    local statuses = {
        ready = {"Studio · PostgreSQL", "Studio · PostgreSQL"},
        persistent_profile_required = {"Persistent character required", "Нужен сохранённый персонаж"},
        economy_secret_missing = {"Set Studio economy Local Secret", "Настройте Local Secret экономики"},
        economy_auth_required = {"Check Host Agent token", "Проверьте токен Host Agent"},
        economy_busy = {"Inventory busy. Reopen to refresh.", "Инвентарь занят. Откройте снова."},
        economy_catalog_outdated = {"Sync the published Items catalog", "Синхронизируйте опубликованный каталог Items"},
        item_not_owned = {"Item no longer belongs to this character", "Предмет больше не у этого персонажа"},
        armor_level_required = {"Higher character level required", "Требуется более высокий уровень"},
        armor_rig_unavailable = {"This armor is unavailable for this character", "Этот комплект недоступен для персонажа"},
        armor_model_unavailable = {"Armor model is unavailable", "Модель брони недоступна"},
        item_equipment_unavailable = {"Item model or balance is unavailable", "Модель или баланс предмета недоступны"},
        equip_failed = {"Could not equip item", "Не удалось экипировать предмет"},
    }
    local actionStatus
    local useMessages = {
        upgrade_success={"Upgrade successful","Улучшение успешно"},
        upgrade_reset={"Upgrade failed","Улучшение не удалось"},
        upgrade_scroll_missing={"Matching Upgrade Scroll required","Нужен свиток этого грейда"},
        upgrade_maximum={"Maximum upgrade reached","Достигнут максимум заточки"},
        upgrade_unavailable={"Upgrade unavailable","Улучшение недоступно"},
        item_unusable = {"This item cannot be used", "Этот предмет нельзя использовать"},
        insufficient_items = {"You no longer have this item", "Предмета больше нет"},
        health_does_not_need_restore = {"No health to restore", "Здоровье уже полное"},
        inventory_changed = {"Inventory changed. Try again.", "Инвентарь изменился. Попробуй ещё раз."},
        inventory_busy = {"Wait a moment", "Подожди немного"},
        equipment_changed = {"Equipment changed. Try again.", "Экипировка изменилась. Попробуй ещё раз."},
        character_unavailable = {"Not available right now", "Сейчас недоступно"},
        invalid_item = {"Item unavailable", "Предмет недоступен"},
    }
    local function drawStatus()
        local lang = if Language.Current()=="ru-ru" then 2 else 1
        local line = if actionStatus then useMessages[actionStatus] or statuses[actionStatus]
            elseif owned and sessionOwned and ownedStatus=="ready" then {"This session only","Только текущая сессия"}
            elseif owned then statuses[ownedStatus] else nil
        local fallback = if actionStatus then {"Action unavailable","Действие недоступно"}
            elseif owned and ownedStatus~="ready" then {"Inventory unavailable","Инвентарь недоступен"} else nil
        panel.Status.Text = if line then line[lang] elseif fallback then fallback[lang] else ""
    end
    function view.SetOwnedStatus(status)
        ownedStatus = status or "economy_unavailable"
        drawStatus()
    end
    function view.SetActionStatus(status)
        actionStatus = status
        drawStatus()
    end
    drawStatus()
    local walletOrder = wallet.DisplayOrder
    local touchLayout, visibleCount
    local refreshGrid, refreshHandFrames, refreshPopup
    local assignmentMode, dockFramed = false,false
    local function updateShortcuts()
        local editing=panel.Root.Visible
        local editingHotbar=editing or (library.Root.Visible and (touchLayout or activeTab=="skills"))
        if assignmentMode~=editingHotbar then
            assignmentMode=editingHotbar
            -- With Global ZIndex, the entire live tree must move together:
            -- icon, cooldown, click target, page button and key/feedback text.
            raiseLayer(bar,if editingHotbar then ASSIGNMENT_LAYER else -ASSIGNMENT_LAYER)
            for _, visual in ipairs(hotbarVisuals) do visual.SetAssignmentFrame(editingHotbar,SELECTED) end
        end
        local showDock=touchLayout==true
        if dockVisible~=showDock then
            dockVisible=showDock
            for _, button in ipairs(actionButtons) do button.Visible=showDock end
        end
        local frameDock=showDock and (editing or library.Root.Visible)
        if dockFramed~=frameDock then
            dockFramed=frameDock
            for _, visual in ipairs(actionVisuals) do visual.SetAssignmentFrame(frameDock,SELECTED) end
        end
    end
    local function resize()
        local width, height = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
        if width <= 0 or height <= 0 then return end
        local desired = Controls.FramePx("InventoryToggle",touchLayout)
        if not touchLayout then
            local size=if desired>0 then math.max(1,math.min(desired,math.floor(width*.26),math.floor(height*.25))) else 44
            panel.Toggle.AnchorPoint = Vector2.new(1,1)
            panel.QuestButtons[1].AnchorPoint=panel.Toggle.AnchorPoint
            for _,launcher in pairs(panel.LibraryToggles) do launcher.AnchorPoint=panel.Toggle.AnchorPoint end
            panel.Toggle.Size = UDim2.fromOffset(size,size)
            panel.Toggle.Position = Controls.Position("InventoryToggle",Panel.DesktopTogglePosition,false)
        end
        local panelScale = panel.Resize(width, height, touchLayout)
        menu.Resize(width,height,touchLayout)
        pagination.Position = UDim2.fromOffset(grid.Position.X.Offset+(grid.Size.X.Offset-150)/2,grid.Position.Y.Offset+grid.Size.Y.Offset+6)
        local inventorySlotSize = if touchLayout then Panel.MobileSlotSize(panelScale) else Panel.SlotSize
        for _, visual in ipairs(inventoryVisuals) do
            visual.Resize(inventorySlotSize, panelScale, if touchLayout then Panel.GearIconSize else nil)
            visual.SetMobileBorder(touchLayout,panelScale)
        end
        if refreshGrid then refreshGrid() end
        local handSize = if touchLayout then Panel.MobileSlotSize(panelScale) else Panel.SlotSize
        for i,hand in ipairs({"left","right"}) do
            local visual = handVisuals[hand]
            local handGap = if touchLayout then 8+1/panelScale else 9
            local start = if touchLayout then (panel.Hands.Size.X.Offset-(2*handSize+handGap))/2 else panel.HandX
            visual.Button.Size = UDim2.fromOffset(handSize,handSize)
            visual.Button.Position = UDim2.fromOffset(start+(i-1)*(handSize+handGap),0)
            visual.Resize(handSize,panelScale)
            visual.SetMobileBorder(touchLayout,panelScale)
        end
        if refreshHandFrames then refreshHandFrames(panelScale) end
        popup.Resize(width,height,panelScale,touchLayout)
        handHint.Update()

        if touchLayout then
            local boxes=MobileLayout.Resolve(width,height,true).skills
            for i, button in ipairs(actionButtons) do
                local box=boxes[i]
                button.Size=UDim2.fromOffset(box.size,box.size)
                button.Position=Controls.Position("ActionShortcuts",UDim2.new(1,-box.x,1,-box.y),true)
                actionVisuals[i].Resize(box.size,1)
            end
        end
        updateShortcuts()
        local count = visibleCount or 0
        if count == 0 then return end
        local columns, size, bottom, centerOffset, gap
        if touchLayout then
            local footer=MobileLayout.Hotbar(width,height)
            columns,size,bottom,centerOffset,gap=count,footer.size,footer.bottom,0,footer.gap
        else
            -- Preserve the desktop layout next to the wallet.
            local rightDock=math.max(panel.Toggle.Size.X.Offset,panel.QuestButtons[1].Size.X.Offset)
            local left,right=plate.AbsoluteSize.X+24,rightDock+24
            local side=math.max(right,left)
            size=math.floor((width-2*side-GAP*(count-1))/count)
            columns,bottom,centerOffset,gap=count,14,0,GAP
            if size<MIN_HOTBAR_SLOT then
                local between=math.floor((width-left-right-GAP*(count-1))/count)
                if between>=MIN_HOTBAR_SLOT then size,centerOffset=between,(left-right)/2 end
            end
            if size<MIN_HOTBAR_SLOT then
                local available=math.max(1,width-16)
                columns=math.clamp(math.floor((available+GAP)/(MIN_HOTBAR_SLOT+GAP)),1,count)
                columns=math.ceil(count/math.ceil(count/columns))
                size=math.floor((available-GAP*(columns-1))/columns)
                bottom+=math.max(plate.AbsoluteSize.Y,44)+8
            end
            local requested=Controls.FramePx("QuickbarSlots",false)
            size=math.clamp(size,1,if requested>0 then requested else MAX_HOTBAR_SLOT)
        end
        local rows = math.ceil(count / columns)
        local pitch = size + gap
        bar.Position = Controls.Position("QuickbarSlots",UDim2.new(0.5,centerOffset,1,-bottom),touchLayout)
        bar.Size = UDim2.fromOffset(pitch * columns - gap, pitch * rows - gap)
        local pagePx=Controls.FramePx("HotbarPage",touchLayout)
        local pageEdge=if pagePx>0 then math.max(1,math.min(pagePx,math.floor(width*.20),math.floor(height*.20)))
            else math.max(16,math.floor(size/2))
        pageButton.Size = UDim2.fromOffset(pageEdge,pageEdge)
        pageButton.Position = Controls.Position("HotbarPage",UDim2.new(0,-GAP,.5,0),touchLayout)
        for i = 1, count do
            local button = hotbar[i]
            local row = math.floor((i - 1) / columns)
            local rowCount = math.min(columns, count - row * columns)
            button.Size = UDim2.fromOffset(size, size)
            button.Position = UDim2.fromOffset(((i - 1) % columns + (columns - rowCount) / 2) * pitch, row * pitch)
            hotbarVisuals[i].Resize(size, 1)
        end
    end
    function view.SetTouchLayout(touch)
        if touchLayout==touch then return end
        touchLayout=touch
        if panel.Root.Visible then
            gui.DisplayOrder = if touch then 1000 else 140
            wallet.DisplayOrder = if touch then walletOrder else 141
        end
        panel.SetTouchTabs(touch)
        visibleCount=if touch then math.min(#hotbar,MobileLayout.HotbarSlots) else #hotbar
        for i,button in ipairs(hotbar) do
            button.Visible=i<=visibleCount
            hotbarVisuals[i].SetShortcutVisible(not touch)
        end
        gui.ScreenInsets=if touch then Enum.ScreenInsets.CoreUISafeInsets else Enum.ScreenInsets.None
        -- Keep HUD anchors in the safe area, but let a dragged window extend past it.
        gui.ClipToDeviceSafeArea=false
        updateShortcuts()
        resize()
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(resize)
    plate:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    plate:GetPropertyChangedSignal("AbsolutePosition"):Connect(resize)
    view.SetTouchLayout(initialTouch)

    function view.SetAvailable(available)
        gui.Enabled = available
        if not available then menu.SetOpen(false) end
        drawCooldowns()
    end
    local pageTransition = false
    function view.SwitchPage(animate, switch)
        if pageTransition then return end
        if not animate then switch(); return end
        pageTransition = true
        local positions = {}
        local distance = 0
        local bottom = gui.AbsolutePosition.Y + gui.AbsoluteSize.Y
        for _, button in ipairs(hotbar) do
            if button.Visible then distance = math.max(distance, bottom - button.AbsolutePosition.Y + 2) end
        end
        local info = TweenInfo.new(.16, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
        for i, button in ipairs(hotbar) do
            if button.Visible then
                positions[i] = button.Position
                TweenService:Create(button, info, {Position = button.Position + UDim2.fromOffset(0, distance)}):Play()
            end
        end
        task.delay(.16, function()
            if not gui.Parent then return end
            switch()
            for i, position in pairs(positions) do
                local button = hotbar[i]
                button.Position = position + UDim2.fromOffset(0, distance)
                TweenService:Create(button, info, {Position = position}):Play()
            end
            task.delay(.16, function() pageTransition = false end)
        end)
    end
    function view.SetOpen(open, surface)
        menu.SetOpen(false)
        local libraryMode=if open and (surface=="skills" or surface=="social") then surface else nil
        if libraryMode then activeTab=libraryMode
        elseif activeTab=="skills" or activeTab=="social" then activeTab="all" end
        panel.SetTab(if libraryMode then "all" else activeTab)
        panel.Root.Visible=open and libraryMode==nil
        library.Set(libraryMode)
        handHint.SetOpen(panel.Root.Visible)
        gui.DisplayOrder = if open then (if touchLayout then 1000 else 140) else 21
        wallet.DisplayOrder = if open and not touchLayout then 141 else walletOrder
        updateShortcuts()
        drawCooldowns()
    end
    local inventoryPage = 1
    local keyRows = {}
    local lastBindings, lastEquipped, lastHands, lastArmor
    function view.InventoryItem(bindings, index)
        local item = bindings.Item(index)
        if item and (not lastEquipped or (item.instanceId or (not owned and item.weaponType and item.slug)) ~= lastEquipped) and (not lastArmor or item.instanceId~=lastArmor) and (activeTab == "all"
            or activeTab == "materials" and (item.kind == "material" or item.kind == "currency" or not item.kind and item.itemId ~= nil)
            or activeTab == "gear" and (item.kind == "tool" or item.kind == "weapon" or item.kind == "armor" or item.weaponType ~= nil)) then
            return item
        end
        return nil
    end
    -- Pack the visible buttons, not the owned rows: a button still represents
    -- its original slot for inspection/drag, even when drawn in another cell.
    local emptySlots = {}
    local function drawBookSlots(visuals, rows, showing, trackCooldown, slotSize, libraryScale, libraryColumns, pitch, pageSize)
        for i, visual in ipairs(visuals) do
            local cell, row = i-1, rows[i]
            local visible = showing and row ~= nil and (not touchLayout or cell < pageSize)
            visual.Button.Visible=visible
            if visible then
                visual.Button.Size=UDim2.fromOffset(slotSize,slotSize)
                visual.Button.Position=UDim2.fromOffset((cell%libraryColumns)*pitch,math.floor(cell/libraryColumns)*pitch)
                visual.Resize(slotSize,libraryScale,if touchLayout and trackCooldown then Panel.GearIconSize else nil,true)
                visual.SetMobileBorder(touchLayout,libraryScale)
                visual.Draw(row)
            end
            if trackCooldown then trackSkill(bookSkills, visual, if visible then row else nil) end
        end
    end
    local function setItemFrame(visual,item,uiScale,framed,baseColor)
        -- Reuse the slot's original UIStroke; no overlay instances or hotbar changes.
        local template=if item and item.itemId then Catalog.Get(item.itemId) else nil
        local color=Rarity.DefinedColor(template)
        local grade=ItemGrade.Weapon(template)
        visual.SetGrade(grade,ItemGrade.Color(grade))
        local stroke=visual.Stroke
        stroke.Enabled=color~=nil or framed
        stroke.Color=color or baseColor
        stroke.Thickness=if color then RARITY_STROKE_PX/uiScale elseif touchLayout then 1/uiScale else 1
        stroke.BorderStrokePosition=if color then Enum.BorderStrokePosition.Inner else defaultGridStrokePosition
    end
    local function drawInventoryCell(visual,item,uiScale,framed)
        visual.Draw(item)
        setItemFrame(visual,item,uiScale,framed,if touchLayout then Panel.AccentStyle.Background else BORDER)
    end
    local function drawInventory(bindings)
        local position = 0
        local uiScale = panel.Root:FindFirstChildOfClass("UIScale").Scale
        local slotSize = if touchLayout then Panel.MobileSlotSize(uiScale) else Panel.SlotSize
        local pitch = slotSize+Panel.SlotGap+(if touchLayout then 1/uiScale else 0)
        local columns = if touchLayout then Panel.MobileColumns else config.InventoryColumns
        local showingKeys = activeTab == "keys"
        local showingSocial = activeTab == "social"
        local showingSkills = activeTab == "skills"
        local libraryColumns,libraryScale,bookPitch,bookSize=columns,uiScale,Panel.SlotSize+Panel.SlotGap,Panel.SlotSize
        local actionParent=library.Grid
        if skillGrid.Parent~=actionParent then skillGrid.Parent=actionParent end
        if socialList.Root.Parent~=actionParent then socialList.Root.Parent=actionParent end
        if library.Root.Visible then
            local count=if showingSocial then #socialList.Rows else math.max(1,#skillRows)
            libraryColumns,libraryScale,bookPitch,bookSize=library.Resize(gui.AbsoluteSize.X,gui.AbsoluteSize.Y,count,touchLayout)
        end
        itemGrid.Visible = not showingKeys and not showingSocial and not showingSkills
        local gridFramed=touchLayout==true and activeTab~="all"
        skillGrid.Visible = showingSkills
        local pageSize = if touchLayout then Panel.MobileColumns*Panel.MobileRows else config.InventorySlots
        local pageCount = math.max(1,math.ceil(config.InventorySlots/pageSize))
        inventoryPage = math.clamp(inventoryPage,1,pageCount)
        local start = (inventoryPage-1)*pageSize
        pagination.Visible = touchLayout and not showingKeys and not showingSocial and not showingSkills
        pageLabel.Text = tostring(inventoryPage).." / "..tostring(pageCount)
        stylePageControl(previousPage,inventoryPage>1)
        stylePageControl(nextPage,inventoryPage<pageCount)
        socialList.Root.Visible = showingSocial
        table.clear(emptySlots)
        for i, itemButton in ipairs(inventory) do
            itemButton.Visible = false
            if not showingKeys and not showingSocial and not showingSkills then
                local item = view.InventoryItem(bindings, i)
                if item then
                    local cell = position-start
                    itemButton.Visible = cell>=0 and cell<pageSize
                    itemButton.Size = UDim2.fromOffset(slotSize,slotSize)
                    itemButton.Position = UDim2.fromOffset((cell%columns)*pitch,math.floor(cell/columns)*pitch)
                    drawInventoryCell(inventoryVisuals[i],item,uiScale,gridFramed)
                    position += 1
                else
                    emptySlots[#emptySlots+1] = i
                end
            end
        end
        for _, index in ipairs(emptySlots) do
            local itemButton = inventory[index]
            local cell = position-start
            itemButton.Visible = cell>=0 and cell<pageSize
            itemButton.Size = UDim2.fromOffset(slotSize,slotSize)
            itemButton.Position = UDim2.fromOffset((cell%columns)*pitch,math.floor(cell/columns)*pitch)
            drawInventoryCell(inventoryVisuals[index],nil,uiScale,gridFramed)
            position += 1
        end
        drawBookSlots(skillVisuals, skillRows, showingSkills, true, bookSize, libraryScale, libraryColumns, bookPitch, config.InventorySlots)
        drawBookSlots(socialList.Visuals, socialList.Rows, showingSocial, false, bookSize, libraryScale, libraryColumns, bookPitch, config.InventorySlots)
        keyList.SetVisible(showingKeys)
        if showingKeys then keyList.Render(keyRows) end
        if refreshPopup then refreshPopup() end
    end
    refreshGrid = function() if lastBindings then drawInventory(lastBindings) end end
    previousPage.Activated:Connect(function()
        if inventoryPage > 1 then inventoryPage -= 1; refreshGrid() end
    end)
    nextPage.Activated:Connect(function()
        if inventoryPage < math.ceil(config.InventorySlots/(Panel.MobileColumns*Panel.MobileRows)) then inventoryPage += 1; refreshGrid() end
    end)
    local handItems = {}
    refreshHandFrames=function(uiScale)
        armorVisual.Resize(panel.ArmorSlot.Size.X.Offset,uiScale,if touchLayout then Panel.GearIconSize else nil)
        setItemFrame(armorVisual,handItems.armor,uiScale,true,if handItems.armor then SELECTED else Panel.EquipmentStyle.Border)
        for hand,visual in pairs(handVisuals) do
            local row=handItems[hand]
            setItemFrame(visual,row,uiScale,true,if touchLayout then BORDER elseif row then SELECTED else Panel.EquipmentStyle.Border)
        end
    end
    function view.HandItem(hand) return handItems[hand] end
    local inspected, inspectedAction, inspectedBusy, inspectedSource
    -- Resolve the actual visible representation of the selected identity.
    -- A moved stack, page switch, equipped weapon or rebound shortcut must
    -- not leave the card attached to a different item in the old cell.
    local function inspectionAnchor(row, preferred)
        if not row or not lastBindings then return nil end
        local id=Bindings.Identity(row)
        local fallback
        local function candidate(button,current)
            if not button or not button.Visible or not current or Bindings.Identity(current)~=id then return nil end
            if row.slot~=nil and current.slot~=row.slot then return nil end
            fallback=fallback or button
            if button==preferred then return button end
            return nil
        end
        if panel.Root.Visible then
            local match=candidate(inventory[row.slot],view.InventoryItem(lastBindings,row.slot))
            if match then return match end
            for hand,button in pairs(hands) do
                match=candidate(button,handItems[hand])
                if match then return match end
            end
        end
        for i,button in ipairs(hotbar) do
            local match=candidate(button,lastBindings.BoundItem(i))
            if match then return match end
        end
        if dockVisible then
            for i,button in ipairs(actionButtons) do
                local match=candidate(button,lastBindings.BoundItem(i,true))
                if match then return match end
            end
        end
        return fallback
    end
    refreshPopup=function()
        local anchor=inspectionAnchor(inspected,inspectedSource)
        popup.Render(if anchor then inspected else nil,inspectedAction,inspectedBusy,anchor)
    end
    function view.RenderPopup(row,action,pending,source)
        inspected,inspectedAction,inspectedBusy,inspectedSource=row,action,pending,source
        refreshPopup()
    end
    function view.SetLeftSkillHover(value) handHint.SetHover(value) end
    function view.ShowLeftSkillHint() handHint.Flash() end
    function view.ClearLeftSkillHint() handHint.Reset() end
    function view.Render(bindings, equipped, layout, equippedArmor)
        lastBindings,lastEquipped,lastHands,lastArmor = bindings,equipped,layout,equippedArmor
        handItems.armor=equippedArmor and bindings.Find(equippedArmor) or nil
        armorVisual.Draw(handItems.armor)
        local dressed = equipped and bindings.Find(equipped)
        local main = if layout=="left" or layout=="both_left" then "left" elseif layout=="right" or layout=="both_right" then "right" else nil
        local both = layout=="both_left" or layout=="both_right"
        for hand, visual in pairs(handVisuals) do
            local linked = both and dressed ~= nil and hand~=main
            handItems[hand] = if hand==main or linked then dressed else nil
            visual.Draw(if hand==main then dressed else nil, linked)
        end
        refreshHandFrames(panel.Root:FindFirstChildOfClass("UIScale").Scale)
        handHint.Render(handItems.left==nil,panel.Root.Visible)
        drawInventory(bindings)
        for i, visual in ipairs(hotbarVisuals) do
            local item = bindings.BoundItem(i)
            visual.Draw(item)
            trackSkill(hotbarSkills, visual, if visual.Button.Visible then item else nil)
            if item and ((item.instanceId or item.slug) == equipped or (item.instanceId~=nil and item.instanceId==equippedArmor)) then
                visual.Button.BackgroundColor3 = Panel.ButtonStyle.SelectedFill
            end
        end
        for i, visual in ipairs(actionVisuals) do
            local row=bindings.BoundItem(i,true)
            visual.Draw(row)
            trackSkill(dockSkills,visual,row)
        end
        drawCooldowns()
        refreshPopup()
    end
    function view.RenderKeys(rows)
        keyRows = rows
        if activeTab == "keys" and lastBindings then drawInventory(lastBindings) end
    end
    function view.RenderSkills(rows, ready)
        table.clear(skillRows)
        table.clear(skillDurations)
        for i,row in ipairs(rows) do
            if i<=#skillButtons then skillRows[i]=row end
            if type(row.cooldownMs)=="number" and row.cooldownMs>0 and row.cooldownMs<=86400000 then
                skillDurations[row.skillId]=row.cooldownMs/1000
            end
        end
        skillStatus.Visible = not ready
        skillStatus.Text = if Language.Current()=="ru-ru" then "Умения недоступны" else "Skills unavailable"
        if lastBindings then drawInventory(lastBindings) end
    end
    function view.SetTab(key)
        activeTab = key
        panel.SetTab(key)
        updateShortcuts()
        if lastBindings then drawInventory(lastBindings) end
        drawCooldowns()
    end
    -- Input mode can change while a desktop-only category is selected.
    local setTouchLayout = view.SetTouchLayout
    function view.SetTouchLayout(touch)
        setTouchLayout(touch)
        if touch and (activeTab == "gear" or activeTab == "materials") then view.SetTab("all") end
        if lastBindings then view.Render(lastBindings,lastEquipped,lastHands,lastArmor) end
    end
    view.SetTab(activeTab)
    for key, tab in panel.Tabs do
        tab.Activated:Connect(function() if tab.Visible and panel.Root.Visible then view.SetTab(key) end end)
    end
    local locale = Language.Changed:Connect(function()
        drawStatus()
        popup.Relocalize()
        handHint.Relocalize()
        if lastBindings then view.Render(lastBindings,lastEquipped,lastHands,lastArmor) end
    end)
    gui.Destroying:Connect(function() locale:Disconnect(); handHint.Reset() end)
    function view.Drag(item, position, source)
        local size = math.max(1,math.min(source.AbsoluteSize.X,source.AbsoluteSize.Y))
        ghost.Size = UDim2.fromOffset(size,size)
        dragVisual.Resize(size,1)
        dragVisual.Draw(item)
        setItemFrame(dragVisual,item,1,true,BORDER)
        view.MoveGhost(position)
        ghost.Visible = true
    end
    function view.MoveGhost(position)
        -- Both positions use CoreUI safe-inset coordinates. Convert to GUI-local.
        ghost.Position = UDim2.fromOffset(position.X - gui.AbsolutePosition.X, position.Y - gui.AbsolutePosition.Y)
    end
    function view.EndDrag()
        if not ghost.Visible then return end
        ghost.Visible=false
        dragVisual.Draw(nil)
        dragVisual.SetGrade(nil,nil)
    end
    function view.Contains(button, position)
        local p,size = button.AbsolutePosition,button.AbsoluteSize
        return button.Visible and p~=nil and size~=nil
            and position.X>=p.X and position.X<p.X+size.X and position.Y>=p.Y and position.Y<p.Y+size.Y
    end
    function view.IsArmorTarget(position)
        return panel.Root.Visible and view.Contains(hands.armor,position)
    end
    function view.IsHandTarget(position)
        return panel.Root.Visible and (view.Contains(hands.left,position) or view.Contains(hands.right,position))
    end
    function view.ShortcutAt(position)
        if dockVisible then
            for i, button in ipairs(actionButtons) do
                if view.Contains(button,position) then return i,true end
            end
        end
        for i, button in ipairs(hotbar) do
            if view.Contains(button,position) then return i,false end
        end
        return nil,false
    end
    function view.DockVisible() return dockVisible end
    return table.freeze(view)
end

return table.freeze(View)
