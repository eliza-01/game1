--!strict
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local RS = game:GetService("ReplicatedStorage")
local Items = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))

local Ui = {
    Background = Color3.fromRGB(25, 21, 17),
    Surface = Color3.fromRGB(35, 29, 23),
    Raised = Color3.fromRGB(48, 39, 28),
    Selected = Color3.fromRGB(74, 54, 31),
    Edge = Color3.fromRGB(111, 87, 56),
    Ink = Color3.fromRGB(246, 232, 209),
    Muted = Color3.fromRGB(199, 183, 162),
    Accent = Color3.fromRGB(238, 195, 115),
    BrightGold = Color3.fromRGB(255, 227, 155),
    ProductName = Color3.new(1, 1, 1),
    ItemPlaceholder = Color3.fromRGB(0, 0, 0),
    ScrollGutter = 7,
    SectionVerticalGutter = 4,
}

function Ui.frame(parent: Instance, name: string, color: Color3?): Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BorderSizePixel = 0
    frame.BackgroundTransparency = if color then 0 else 1
    if color then frame.BackgroundColor3 = color end
    frame.Parent = parent
    return frame
end

function Ui.border(object: GuiObject, color: Color3?): UIStroke
    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = color or Ui.Edge
    stroke.Parent = object
    return stroke
end

function Ui.text(parent: Instance, value: string, size: number, color: Color3?, bold: boolean?): TextLabel
    local label = Instance.new("TextLabel")
    label.AutoLocalize = false
    label.BackgroundTransparency = 1
    label.TextSize = size
    label.Font = if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium
    label.TextColor3 = color or Ui.Ink
    label.Text = value
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.Parent = parent
    return label
end

function Ui.button(parent: Instance, name: string, value: string): TextButton
    local button = Instance.new("TextButton")
    button.Name = name
    button.AutoLocalize = false
    button.Text = value
    button.Font = Enum.Font.GothamBold
    button.TextColor3 = Ui.Accent
    button.TextSize = 14
    button.BorderSizePixel = 0
    button.BackgroundColor3 = Ui.Raised
    button.Parent = parent
    return button
end

function Ui.icon(parent: GuiObject, key: string, size: number, scale: number?, roundPx: number?): Frame
    local icon = Ui.frame(parent, "ItemIcon", Ui.Background)
    icon.Size = UDim2.fromOffset(size, size)
    if roundPx then
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0,roundPx)
        corner.Parent = icon
    end
    if Icons.Has(key) then
        local _, canvas = Icons.Mount(icon, key, Color3.new(1, 1, 1), scale or 0.83)
        if roundPx then Icons.RoundAtlasImage(canvas,roundPx) end
    else
        local fallback = Ui.text(icon, "◇", math.floor(size / 2), Ui.Muted)
        fallback.Size = UDim2.fromScale(1, 1)
        fallback.TextXAlignment = Enum.TextXAlignment.Center
    end
    return icon
end

-- Keep the adjacent authored/localized item label. Never substitute unrelated art.
function Ui.itemIcon(parent: GuiObject, slug: string, size: number): Frame
    local item = Items.GetBySlug(slug)
    local key = item and item.iconKey
    if type(key) == "string" and key ~= "" and Icons.Has(key) then return Ui.icon(parent, key, size) end
    local tile = Ui.frame(parent, "UnillustratedItem", Ui.ItemPlaceholder)
    tile.Size = UDim2.fromOffset(size, size)
    tile.Active = false
    return tile
end

local ICON_BORDER = 3
local ICON_GAP = 2
local ICON_INSET = ICON_BORDER + ICON_GAP

function Ui.framedIcon(parent: GuiObject, key: string, size: number): Frame
    local shell = Ui.frame(parent, "IconFrame", Ui.Background)
    local side = size + 2 * ICON_INSET
    shell.Size = UDim2.fromOffset(side, side)
    shell.Active = false
    local corners = Instance.new("UICorner")
    corners.CornerRadius = UDim.new(0, 3)
    corners.Parent = shell
    local stroke = Ui.border(shell, Ui.Accent)
    stroke.Name = "IconBorder"
    stroke.Thickness = ICON_BORDER
    stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
    local art = Ui.icon(shell, key, size, 1)
    art.Position = UDim2.fromOffset(ICON_INSET, ICON_INSET)
    return shell
end

function Ui.scroll(parent: Instance, name: string, centered: boolean?): ScrollingFrame
    local scroll = Instance.new("ScrollingFrame")
    scroll.Name = name
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.CanvasSize = UDim2.fromOffset(0, 0)
    scroll.ScrollingDirection = Enum.ScrollingDirection.Y
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ScrollBarThickness = 4
    scroll.ScrollBarImageColor3 = Ui.Accent
    scroll.VerticalScrollBarInset = if centered then Enum.ScrollBarInset.None else Enum.ScrollBarInset.Always
    scroll.Parent = parent
    local padding = Instance.new("UIPadding")
    -- Reserve matching gutters; the scrollbar must not shift the optical center.
    padding.PaddingLeft = UDim.new(0, if centered then Ui.ScrollGutter else 1)
    padding.PaddingRight = UDim.new(0, if centered then Ui.ScrollGutter else 5)
    padding.PaddingTop = UDim.new(0, if centered then Ui.SectionVerticalGutter else 1)
    padding.PaddingBottom = UDim.new(0, 4)
    padding.Parent = scroll
    return scroll
end

return table.freeze(Ui)
