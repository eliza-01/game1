-- Read-only card from the same registered catalog as the inventory.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Popup = {}
local SURFACE = Color3.fromRGB(22,31,38)
local BORDER = Color3.fromRGB(100,103,111)
local INK = Color3.fromRGB(239,234,223)
local MUTED = Color3.fromRGB(158,174,183)
local function text(parent, kind, name, size, color, bold)
    local label = Instance.new(kind)
    label.Name = name
    label.AutoLocalize = false
    label:SetAttribute("Game1ManualLocale",true)
    label.TextSize = size
    label.Font = if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium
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
    shape(card,10)
    local stroke = Instance.new("UIStroke")
    stroke.Color = BORDER
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = card
    local close = text(card,"TextButton","Dismiss",20,INK,true)
    close.BackgroundColor3 = buttonStyle.Fill
    close.BackgroundTransparency = 0
    close.AnchorPoint = Vector2.new(1,0)
    close.Position = UDim2.new(1,-6,0,6)
    close.Size = UDim2.fromOffset(42,40)
    close.Text = "×"
    shape(close,6)
    local title = text(card,"TextLabel","ItemName",16,INK,true)
    title.Position = UDim2.fromOffset(12,6)
    title.Size = UDim2.new(1,-69,0,42)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextWrapped = true
    title.TextTruncate = Enum.TextTruncate.AtEnd
    local summary = text(card,"TextLabel","ItemSummary",12,MUTED,true)
    summary.TextXAlignment = Enum.TextXAlignment.Left
    summary.Position = UDim2.fromOffset(12,49)
    summary.Size = UDim2.new(1,-24,0,24)
    summary.TextTruncate = Enum.TextTruncate.AtEnd
    local details = Instance.new("ScrollingFrame")
    details.Name = "DescriptionScroll"
    details.BackgroundTransparency = 1
    details.BorderSizePixel = 0
    details.ScrollBarThickness = 4
    details.ScrollingDirection = Enum.ScrollingDirection.Y
    details.AutomaticCanvasSize = Enum.AutomaticSize.Y
    details.CanvasSize = UDim2.fromOffset(0,0)
    details.Position = UDim2.fromOffset(12,76)
    details.ZIndex = 12
    details.Parent = card
    local description = text(details,"TextLabel","ItemDescription",14,INK,false)
    description.Size = UDim2.new(1,-7,0,0)
    description.AutomaticSize = Enum.AutomaticSize.Y
    description.TextXAlignment = Enum.TextXAlignment.Left
    description.TextYAlignment = Enum.TextYAlignment.Top
    description.TextWrapped = true
    local use = text(card,"TextButton","ItemAction",14,buttonStyle.Accent,true)
    use.BackgroundColor3 = buttonStyle.SelectedFill
    use.BackgroundTransparency = 0
    use.AnchorPoint = Vector2.new(0,1)
    use.Position = UDim2.new(0,10,1,-9)
    use.Size = UDim2.new(1,-20,0,43)
    shape(use,7)
    local kinds = {tool={"Tool","Инструмент"},weapon={"Weapon","Оружие"},currency={"Currency","Валюта"},material={"Material","Материал"}}
    local labels = {use={"Use","Использовать"},equip={"Equip","Экипировать"},unequip={"Unequip","Снять"}}
    local prior, item, action, busy
    local function draw()
        card.Visible = item ~= nil
        if not item then prior = nil; return end
        local lang = if Language.Current()=="ru-ru" then 2 else 1
        local key = "items." .. item.slug
        local template = item.itemId and Catalog.Get(item.itemId)
        title.Text = if Language.Has(key) then Language.Translate(key)
            elseif item.name and item.name~="" then item.name else item.slug
        local kind = kinds[item.kind] or (item.weaponType and kinds.weapon)
        local amount = not item.instanceId and item.quantity
        summary.Text = (if kind then kind[lang] else (if lang==2 then "Предмет" else "Item"))
            .. (if type(amount)=="number" then "  ·  ×"..amount else "")
        local descriptionKey = key .. ".description"
        description.Text = if Language.Has(descriptionKey) then Language.Translate(descriptionKey)
            elseif template and type(template.description)=="string" and template.description~="" then template.description
            elseif lang==2 then "Описания пока нет." else "No description yet."
        local id = item.instanceId or item.itemId or item.slug
        if id ~= prior then details.CanvasPosition=Vector2.new(0,0); prior=id end
        use.Visible = action ~= nil
        use.Text = if action then labels[action][lang] else ""
        use.Active = not busy
        use.Interactable = not busy
        use.AutoButtonColor = not busy
        use.BackgroundTransparency = if busy then .45 else 0
        details.Size = UDim2.new(1,-24,1,if action then -134 else -87)
    end
    return {
        Root=card, Close=close, Use=use,
        Render=function(row, selectedAction, pending) item,action,busy=row,selectedAction,pending;draw() end,
        Relocalize=draw,
        Resize=function(width,height,scale,touch)
            local truncate=if touch then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd
            close.TextTruncate,use.TextTruncate=truncate,truncate
            if not touch and width>=780 and height>=590 then
                -- Put the non-modal card over the stat area, not the item grid/hands.
                card.AnchorPoint=Vector2.new(0,0)
                card.Position=UDim2.new(.5,-340*scale,.46,94*scale)
                card.Size=UDim2.fromOffset(216*scale,185)
            else
                card.AnchorPoint=Vector2.new(.5,.5)
                card.Position=UDim2.fromScale(.5,.44)
                card.Size=UDim2.fromOffset(math.min(348,width-20),math.min(235,height-24))
            end
        end,
    }
end

return table.freeze(Popup)
