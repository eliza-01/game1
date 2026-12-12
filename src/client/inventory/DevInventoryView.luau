-- PC-only minimal view: nine inventory slots, ten shortcuts and one reusable
-- drag ghost. Only the inventory grid has a dark background.
local View = {}
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local GAP = 4
local EMPTY = Color3.fromRGB(25, 27, 31)
local RED = Color3.fromRGB(164, 37, 39)
local WHITE = Color3.fromRGB(247, 241, 238)
local BORDER = Color3.fromRGB(100, 103, 111)
local SELECTED = Color3.fromRGB(225, 190, 110)

local function frame(parent, name, z)
    local object = Instance.new("Frame")
    object.Name = name
    object.BorderSizePixel = 0
    object.BackgroundTransparency = 1
    object.ZIndex = z
    object.Parent = parent
    return object
end

local function slot(parent, name, z)
    local button = Instance.new("TextButton")
    button.Name = name
    button.Text = ""
    button.AutoButtonColor = false
    button.Active = true
    button.Selectable = false
    button.BorderSizePixel = 0
    button.BackgroundColor3 = EMPTY
    button.BackgroundTransparency = 0.1
    button.TextColor3 = WHITE
    button.Font = Enum.Font.GothamBold
    button.TextScaled = true
    button.ZIndex = z
    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = BORDER
    stroke.Thickness = 1
    stroke.Parent = button
    button.Parent = parent
    return button, stroke
end

function View.Create(wallet, plate, coin, config)
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1DevInventory"
    gui.ResetOnSpawn = false
    gui.ScreenInsets = Enum.ScreenInsets.None
    gui.ClipToDeviceSafeArea = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
    gui.DisplayOrder = 21
    gui.Enabled = false
    gui.Parent = wallet.Parent
    local grid = frame(gui, "Inventory", 2)
    grid.BackgroundColor3 = Color3.new(0, 0, 0)
    grid.BackgroundTransparency = 0.36
    grid.Active = true
    grid.AnchorPoint = Vector2.new(0.5, 0.5)
    grid.Position = UDim2.fromScale(0.5, 0.5)
    grid.Visible = false
    local bar = frame(gui, "Hotbar", 2)
    bar.AnchorPoint = Vector2.new(0.5, 1)
    bar.Position = UDim2.new(0.5, 0, 1, -14)
    local inventory, hotbar, strokes = {}, {}, {}
    for i = 1, config.InventorySlots do inventory[i] = slot(grid, "Item" .. i, 3) end
    for i = 1, config.HotbarSlots do hotbar[i], strokes[i] = slot(bar, "Shortcut" .. i, 3) end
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

    -- The wallet owns the original coin Frame; no transparent sibling hitbox
    -- and no separate position/anchor synchronization.
    local view = {Gui = gui, Toggle = coin, Inventory = inventory, Hotbar = hotbar}
    local walletOrder = wallet.DisplayOrder
    local function resize()
        local width, height = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
        -- Reserve the wallet's left footprint at narrow desktop resolutions.
        local walletWidth = plate.AbsoluteSize.X + 24
        local available = math.max(10, width - 2 * walletWidth)
        local size = math.max(1, math.min(48, math.floor((available - GAP * 9) / 10)))
        local itemSize = math.max(1, math.min(60, math.floor((height - 90) / 3), math.floor((width - 16) / 3)))
        bar.Size = UDim2.fromOffset(size * 10 + GAP * 9, size)
        grid.Size = UDim2.fromOffset(itemSize * 3 + GAP * 2, itemSize * 3 + GAP * 2)
        for i, button in ipairs(inventory) do
            button.Size = UDim2.fromOffset(itemSize, itemSize)
            button.Position = UDim2.fromOffset((i - 1) % 3 * (itemSize + GAP), math.floor((i - 1) / 3) * (itemSize + GAP))
        end
        for i, button in ipairs(hotbar) do
            button.Size = UDim2.fromOffset(size, size)
            button.Position = UDim2.fromOffset((i - 1) * (size + GAP), 0)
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
        grid.Visible = open
        gui.DisplayOrder = open and 140 or 21
        wallet.DisplayOrder = open and 141 or walletOrder
    end
    local function draw(button, item)
        button.Text = item and config.StubLetters[item.weaponType] or ""
        button.BackgroundColor3 = item and RED or EMPTY
        local icon = button:FindFirstChild("MaterialIcon")
        if item and item.itemId then
            button.Text = tostring(item.quantity)
            if not (item.iconKey and Icons.Has(item.iconKey)) then button.Text = item.name .. " ×" .. item.quantity end
            button.BackgroundColor3 = EMPTY
            button.TextXAlignment = Enum.TextXAlignment.Right
            button.TextYAlignment = Enum.TextYAlignment.Bottom
            if icon and icon:GetAttribute("ItemId") ~= item.itemId then icon:Destroy(); icon = nil end
            if not icon and item.iconKey and Icons.Has(item.iconKey) then
                icon = Instance.new("Frame")
                icon.Name = "MaterialIcon"
                icon.BackgroundTransparency = 1
                icon.ZIndex = button.ZIndex
                icon.Active = false
                icon.Size = UDim2.fromScale(0.7, 0.7)
                icon.Position = UDim2.fromScale(0.05, 0.05)
                icon.Parent = button
                Icons.Mount(icon, item.iconKey)
                icon:SetAttribute("ItemId", item.itemId)
            end
        else
            if icon then icon:Destroy() end
            button.TextXAlignment = Enum.TextXAlignment.Center
            button.TextYAlignment = Enum.TextYAlignment.Center
        end
    end
    function view.Render(bindings, equipped)
        for i, button in ipairs(inventory) do draw(button, bindings.Item(i)) end
        for i, button in ipairs(hotbar) do
            local bound = bindings.Bound(i)
            local item = bound and bindings.Item(bound)
            draw(button, item)
            strokes[i].Color = item and item.slug == equipped and SELECTED or BORDER
        end
    end
    function view.Drag(item, position, source)
        ghost.Text = config.StubLetters[item.weaponType]
        ghost.Size = UDim2.fromOffset(source.AbsoluteSize.X, source.AbsoluteSize.Y)
        view.MoveGhost(position)
        ghost.Visible = true
    end
    function view.MoveGhost(position)
        -- Both positions use CoreUI safe-inset coordinates. Convert to GUI-local.
        ghost.Position = UDim2.fromOffset(position.X - gui.AbsolutePosition.X, position.Y - gui.AbsolutePosition.Y)
    end
    function view.EndDrag() ghost.Visible = false end
    function view.HotbarAt(position)
        for i, button in ipairs(hotbar) do
            local p, size = button.AbsolutePosition, button.AbsoluteSize
            if position.X >= p.X and position.X < p.X + size.X and position.Y >= p.Y and position.Y < p.Y + size.Y then
                return i
            end
        end
        return nil
    end
    return table.freeze(view)
end

return table.freeze(View)
