-- Inventory, action shortcuts and committed equipment presentation.
local View = {}
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Panel = require(script.Parent:WaitForChild("InventoryPanel"))
local KeyList = require(script.Parent:WaitForChild("InventoryKeyList"))
local SlotVisual = require(script.Parent:WaitForChild("InventorySlotVisual"))
local Popup = require(script.Parent:WaitForChild("InventoryItemPopup"))
local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))
local GAP = 4
local MIN_HOTBAR_SLOT = 24
local MAX_HOTBAR_SLOT = 48
local EMPTY = Color3.fromRGB(25, 27, 31)
local ITEM_PLACEHOLDER = Color3.fromRGB(0, 0, 0)
local RED = Color3.fromRGB(164, 37, 39)
local WHITE = Color3.fromRGB(247, 241, 238)
local BORDER = Color3.fromRGB(100, 103, 111)
local SELECTED = Color3.fromRGB(225, 190, 110)
local SLOT_THEME = table.freeze({Empty = EMPTY, Unillustrated = ITEM_PLACEHOLDER, Legacy = RED,
    Ink = WHITE, Border = BORDER, Badge = Panel.ActiveTabStyle})

local function frame(parent, name, z)
    local object = Instance.new("Frame")
    object.Name = name
    object.BorderSizePixel = 0
    object.BackgroundTransparency = 1
    object.ZIndex = z
    object.Parent = parent
    return object
end

function View.Create(wallet, plate, config, shortcutsEnabled, owned, sessionOwned, keyLabels, touchOnly)
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1DevInventory"
    gui.ResetOnSpawn = false
    gui.ScreenInsets = if touchOnly then Enum.ScreenInsets.CoreUISafeInsets else Enum.ScreenInsets.None
    gui.ClipToDeviceSafeArea = touchOnly
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
    gui.DisplayOrder = 21
    gui.Enabled = false
    gui.Parent = wallet.Parent
    local panel = Panel.Create(gui,config)
    if touchOnly then panel.Toggle.Visible = false end -- wallet coin opens the same inventory
    local popup = Popup.Create(gui,Panel.ActiveTabStyle)
    local hands, handVisuals = {}, {}
    for i, hand in ipairs({"left", "right"}) do
        local visual = SlotVisual.Create(panel.Hands, "Weapon_"..hand, 3, SLOT_THEME, config.StubLetters, nil, true)
        hands[hand], handVisuals[hand] = visual.Button, visual
        visual.Button.Size = UDim2.fromOffset(Panel.SlotSize,Panel.SlotSize)
        visual.Button.Position = UDim2.fromOffset(panel.HandX+(i-1)*(Panel.SlotSize+9),0)
    end
    local grid = panel.Grid
    local keyList = KeyList.Create(grid)
    local bar = frame(gui, "Hotbar", 2)
    bar.AnchorPoint = Vector2.new(0.5, 1)
    bar.Position = UDim2.new(0.5, 0, 1, -14)
    local inventory, hotbar = {}, {}
    local inventoryVisuals, hotbarVisuals = {}, {}
    for i = 1, config.InventorySlots do
        local visual = SlotVisual.Create(grid, "Item" .. i, 3, SLOT_THEME, config.StubLetters)
        inventory[i], inventoryVisuals[i] = visual.Button, visual
    end
    if shortcutsEnabled then
        for i = 1, config.HotbarSlots do
            local visual = SlotVisual.Create(bar, "Shortcut" .. i, 3, SLOT_THEME, config.StubLetters, keyLabels[i] or "")
            hotbar[i], hotbarVisuals[i] = visual.Button, visual
        end
    end
    local ghost = Instance.new("TextLabel")
    ghost.Name = "DragGhost"
    ghost.AnchorPoint = Vector2.new(0.5, 0.5)
    ghost.BackgroundColor3 = RED
    ghost.BorderSizePixel = 0
    ghost.BackgroundTransparency = 0.15
    ghost.TextColor3 = WHITE
    ghost.TextScaled = true
    ghost.Font = Enum.Font.GothamBold
    ghost.ZIndex = 5
    ghost.Active = false
    ghost:SetAttribute("WorldInputPassthrough", true)
    ghost.Visible = false
    ghost.Parent = gui

    local view = {Gui = gui, Toggle = panel.Toggle, Close = panel.Close, Inventory = inventory, Hotbar = hotbar,
        Hands = hands, PopupRoot = popup.Root, PopupClose = popup.Close, PopupUse = popup.Use, RenderPopup = popup.Render,
        RenderStats = panel.RenderStats, StatAttributes = Panel.StatAttributes}
    local ownedStatus = "ready"
    local statuses = {
        ready = {"Studio · PostgreSQL", "Studio · PostgreSQL"},
        persistent_profile_required = {"Persistent character required", "Нужен сохранённый персонаж"},
        economy_secret_missing = {"Set Studio economy Local Secret", "Настройте Local Secret экономики"},
        economy_auth_required = {"Check Host Agent token", "Проверьте токен Host Agent"},
        economy_busy = {"Inventory busy. Reopen to refresh.", "Инвентарь занят. Откройте снова."},
        economy_catalog_outdated = {"Sync the published Items catalog", "Синхронизируйте опубликованный каталог Items"},
        item_not_owned = {"Item no longer belongs to this character", "Предмет больше не у этого персонажа"},
        item_equipment_unavailable = {"Item model or balance is unavailable", "Модель или баланс предмета недоступны"},
        equip_failed = {"Could not equip item", "Не удалось экипировать предмет"},
    }
    local actionStatus
    local useMessages = {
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
    local function resize()
        local width, height = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
        if width <= 0 or height <= 0 then return end
        local panelScale = panel.Resize(width, height)
        for _, visual in ipairs(inventoryVisuals) do visual.Resize(Panel.SlotSize, panelScale) end
        for _, visual in pairs(handVisuals) do visual.Resize(Panel.SlotSize,panelScale) end
        popup.Resize(width,height,panelScale,touchOnly)

        local count = #hotbar
        if count == 0 then return end
        -- Keep the familiar centered row where it fits beside the wallet.
        local left, right = plate.AbsoluteSize.X + 24, 68
        local side = math.max(right, left)
        local size = math.floor((width - 2 * side - GAP * (count - 1)) / count)
        local columns, bottom, centerOffset = count, 14, 0
        if size < MIN_HOTBAR_SLOT then
            local between = math.floor((width - left - right - GAP * (count - 1)) / count)
            if between >= MIN_HOTBAR_SLOT then size, centerOffset = between, (left - right) / 2 end
        end
        if touchOnly or size < MIN_HOTBAR_SLOT then
            -- Reclaim the full width above the coin and inventory toggle. Wrap
            -- only when another row is needed to keep the key hints legible.
            local available = math.max(1, width - 16)
            local minSlot = if touchOnly then 42 else MIN_HOTBAR_SLOT
            columns = math.clamp(math.floor((available + GAP) / (minSlot + GAP)), 1, count)
            columns = math.ceil(count / math.ceil(count / columns))
            size = math.floor((available - GAP * (columns - 1)) / columns)
            if touchOnly then
                local mobile = MobileLayout.Resolve(width,height)
                bottom = math.max(mobile.contextBottom, mobile.stick + mobile.margin + mobile.gap + plate.AbsoluteSize.Y) + 8
                centerOffset = 0
            else
                bottom += math.max(plate.AbsoluteSize.Y, 44) + 8
            end
        end
        size = math.clamp(size, 1, MAX_HOTBAR_SLOT)
        local rows = math.ceil(count / columns)
        local pitch = size + GAP
        bar.Position = UDim2.new(0.5, centerOffset, 1, -bottom)
        bar.Size = UDim2.fromOffset(pitch * columns - GAP, pitch * rows - GAP)
        for i, button in ipairs(hotbar) do
            local row = math.floor((i - 1) / columns)
            local rowCount = math.min(columns, count - row * columns)
            button.Size = UDim2.fromOffset(size, size)
            button.Position = UDim2.fromOffset(((i - 1) % columns + (columns - rowCount) / 2) * pitch, row * pitch)
            hotbarVisuals[i].Resize(size, 1)
        end
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    plate:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    resize()

    function view.SetAvailable(available)
        gui.Enabled = available
        -- The wallet owns the coin and always consumes its pointer input.
        -- Controller.canUse gates the inventory, not the coin presentation.
    end
    function view.SetOpen(open)
        panel.Root.Visible = open
        gui.DisplayOrder = open and 140 or 21
        wallet.DisplayOrder = open and 141 or walletOrder
    end
    local activeTab = "all"
    local keyRows = {}
    local lastBindings, lastEquipped, lastHands
    function view.InventoryItem(bindings, index)
        local item = bindings.Item(index)
        if item and (not lastEquipped or (item.instanceId or (not owned and item.weaponType and item.slug)) ~= lastEquipped) and (activeTab == "all"
            or activeTab == "materials" and (item.kind == "material" or item.kind == "currency" or not item.kind and item.itemId ~= nil)
            or activeTab == "gear" and (item.kind == "tool" or item.kind == "weapon" or item.weaponType ~= nil)) then
            return item
        end
        return nil
    end
    local function drawInventory(bindings)
        local position = 0
        local pitch = Panel.SlotSize+Panel.SlotGap
        local columns = config.InventoryColumns
        local empty = {}
        local showingKeys = activeTab == "keys"
        for i, itemButton in ipairs(inventory) do
            local item = view.InventoryItem(bindings, i)
            itemButton.Visible = not showingKeys
            if itemButton.Visible then
                if not shortcutsEnabled and not item then
                    table.insert(empty,i)
                    continue
                end
                itemButton.Size = UDim2.fromOffset(Panel.SlotSize,Panel.SlotSize)
                itemButton.Position = UDim2.fromOffset(position%columns*pitch,math.floor(position/columns)*pitch)
                position += 1
                inventoryVisuals[i].Draw(item)
            end
        end
        for _, index in ipairs(empty) do
            local itemButton = inventory[index]
            itemButton.Size = UDim2.fromOffset(Panel.SlotSize,Panel.SlotSize)
            itemButton.Position = UDim2.fromOffset(position%columns*pitch,math.floor(position/columns)*pitch)
            position += 1
            inventoryVisuals[index].Draw(nil)
        end
        keyList.SetVisible(showingKeys)
        if showingKeys then keyList.Render(keyRows) end
        panel.EmptyCategory.Visible = if showingKeys then #keyRows == 0 else position == 0
    end
    local handItems = {}
    function view.HandItem(hand) return handItems[hand] end
    function view.Render(bindings, equipped, layout)
        lastBindings,lastEquipped,lastHands = bindings,equipped,layout
        local dressed = equipped and bindings.Find(equipped)
        local main = if layout=="left" or layout=="both_left" then "left" elseif layout=="right" or layout=="both_right" then "right" else nil
        local both = layout=="both_left" or layout=="both_right"
        for hand, visual in pairs(handVisuals) do
            local linked = both and dressed ~= nil and hand~=main
            handItems[hand] = if hand==main or linked then dressed else nil
            visual.Draw(if hand==main then dressed else nil, linked)
            visual.Stroke.Color = if handItems[hand] then SELECTED else BORDER
        end
        drawInventory(bindings)
        for i, visual in ipairs(hotbarVisuals) do
            local bound = bindings.Bound(i)
            local item = bound and bindings.Item(bound)
            visual.Draw(item)
            visual.Stroke.Color = item and (item.instanceId or item.slug) == equipped and SELECTED or BORDER
        end
    end
    function view.RenderKeys(rows)
        keyRows = rows
        if activeTab == "keys" and lastBindings then drawInventory(lastBindings) end
    end
    function view.SetTab(key)
        activeTab = key
        panel.SetTab(key)
        if lastBindings then drawInventory(lastBindings) end
    end
    view.SetTab(activeTab)
    for key, tab in panel.Tabs do
        tab.Activated:Connect(function() view.SetTab(key) end)
    end
    local locale = Language.Changed:Connect(function()
        drawStatus()
        popup.Relocalize()
        if lastBindings then view.Render(lastBindings,lastEquipped,lastHands) end
    end)
    gui.Destroying:Connect(function() locale:Disconnect() end)
    function view.Drag(item, position, source)
        ghost.Text = config.StubLetters[item.weaponType] or item.name or item.slug
        ghost.Size = UDim2.fromOffset(source.AbsoluteSize.X, source.AbsoluteSize.Y)
        view.MoveGhost(position)
        ghost.Visible = true
    end
    function view.MoveGhost(position)
        -- Both positions use CoreUI safe-inset coordinates. Convert to GUI-local.
        ghost.Position = UDim2.fromOffset(position.X - gui.AbsolutePosition.X, position.Y - gui.AbsolutePosition.Y)
    end
    function view.EndDrag() ghost.Visible = false end
    function view.Contains(button, position)
        local p,size = button.AbsolutePosition,button.AbsoluteSize
        return button.Visible and p~=nil and size~=nil
            and position.X>=p.X and position.X<p.X+size.X and position.Y>=p.Y and position.Y<p.Y+size.Y
    end
    function view.HotbarAt(position)
        for i, button in ipairs(hotbar) do
            if view.Contains(button,position) then return i end
        end
        return nil
    end
    return table.freeze(view)
end

return table.freeze(View)
