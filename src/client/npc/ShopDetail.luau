--!strict
local Ui = require(script.Parent:WaitForChild("ShopUi"))

local Detail = {}

function Detail.render(scroll: ScrollingFrame, recipe: any, strings: { [string]: string }, itemInfo: (string) -> (string, string?), offerName: (any) -> string)
    local previous = scroll:FindFirstChild("Content")
    if previous then previous:Destroy() end
    scroll.CanvasPosition = Vector2.zero

    local content = Ui.frame(scroll, "Content")
    content.Size = UDim2.new(1, 0, 0, 0)
    content.AutomaticSize = Enum.AutomaticSize.Y
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = content

    local order = 0
    local function layoutItem(object: GuiObject)
        order += 1
        object.LayoutOrder = order
    end
    local function block(value: string, size: number, color: Color3, bold: boolean?)
        local label = Ui.text(content, value, size, color, bold)
        label.TextTruncate = Enum.TextTruncate.None
        label.TextWrapped = true
        label.Size = UDim2.new(1, 0, 0, 0)
        label.AutomaticSize = Enum.AutomaticSize.Y
        layoutItem(label)
    end
    if not recipe then
        block(strings.empty, 14, Ui.Muted)
        return
    end

    local product = recipe.product or {}
    local slug = tostring(product.slug or "")
    local _, description = itemInfo(slug)
    local name = offerName(recipe)
    local hero = Ui.frame(content, "Product")
    hero.Size = UDim2.new(1, 0, 0, 48)
    hero.AutomaticSize = Enum.AutomaticSize.Y
    layoutItem(hero)
    Ui.itemIcon(hero, slug, 44).Position = UDim2.fromOffset(0, 2)

    local identification = Ui.frame(hero, "Identification")
    identification.Position = UDim2.fromOffset(56, 0)
    identification.Size = UDim2.new(1, -56, 0, 0)
    identification.AutomaticSize = Enum.AutomaticSize.Y
    local textLayout = Instance.new("UIListLayout")
    textLayout.SortOrder = Enum.SortOrder.LayoutOrder
    textLayout.Padding = UDim.new(0, 3)
    textLayout.Parent = identification
    local title = Ui.text(identification, name, 16, Ui.ProductName, true)
    title.Name = "ProductName"
    title.LayoutOrder = 1
    title.TextWrapped = true
    title.TextTruncate = Enum.TextTruncate.None
    title.Size = UDim2.new(1, 0, 0, 0)
    title.AutomaticSize = Enum.AutomaticSize.Y
    local quantity = Ui.text(identification, "×" .. tostring(product.count or 1), 13, Ui.BrightGold)
    quantity.Name = "Quantity"
    quantity.LayoutOrder = 2
    quantity.Size = UDim2.new(1, 0, 0, 20)
    if description and description ~= "" then block(description, 13, Ui.Muted) end
    local divider = Ui.frame(content, "Divider", Ui.Edge)
    divider.Size = UDim2.new(1, 0, 0, 1)
    layoutItem(divider)
    block(strings.required, 14, Ui.Accent, true)

    local ingredients = recipe.ingredients or {}
    if #ingredients == 0 then block(strings.noIngredients, 13, Ui.Muted) end
    for _, entry in ipairs(ingredients) do
        local ingredient = tostring(entry.slug or entry[1] or "")
        local count = "×" .. tostring(entry.count or entry[2] or 0)
        local row = Ui.frame(content, "Ingredient", Ui.Background)
        row.Size = UDim2.new(1, 0, 0, 36)
        layoutItem(row)
        Ui.itemIcon(row, ingredient, 28).Position = UDim2.fromOffset(4, 4)
        local ingredientName = itemInfo(ingredient)
        local label = Ui.text(row, ingredientName, 13, Ui.Ink, true)
        label.Name = "IngredientName"
        label.Position = UDim2.fromOffset(40, 0)
        label.Size = UDim2.new(1, -115, 1, 0)
        local amount = Ui.text(row, count, 13, Ui.BrightGold, true)
        amount.Name = "Quantity"
        amount.Position = UDim2.new(1, -72, 0, 0)
        amount.Size = UDim2.new(0, 64, 1, 0)
        amount.TextXAlignment = Enum.TextXAlignment.Right
    end
end

return table.freeze(Detail)
