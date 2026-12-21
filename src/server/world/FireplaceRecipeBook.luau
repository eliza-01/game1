--!strict
-- Authoritative fireplace recipes. References are catalog slugs so balance,
-- icons and names stay with the item catalog rather than a second item list.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Items = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))
local authored = {
    {result = "chicken_roasted", ingredients = {{slug = "chicken_raw", count = 1}}},
    {result = "vegetable_salad", ingredients = {{slug = "cucumber", count = 1}, {slug = "tomato", count = 1}}},
    {result = "soup", ingredients = {{slug = "cabbage", count = 1}, {slug = "carrot", count = 1}, {slug = "onion", count = 1}}},
    {result = "fried_eggs", ingredients = {{slug = "eggs", count = 1}}},
}
local Book = {}
local indexed, ordered = {}, {}

local function itemView(item, count)
    return table.freeze({itemId = item.id, name = item.name, nameKey = "items." .. item.slug,
        iconKey = item.iconKey, count = count})
end

for _, row in ipairs(authored) do
    local output = Items.GetBySlug(row.result)
    local cost, inputs, available = {}, {}, true
    for _, ingredient in ipairs(row.ingredients) do
        local item = Items.GetBySlug(ingredient.slug)
        if not item or item.kind ~= "material" or item.retired == true
            or ingredient.count < 1 or ingredient.count % 1 ~= 0 then
            available = false
            break
        end
        if not cost[item.id] then table.insert(inputs, item) end
        cost[item.id] = (cost[item.id] or 0) + ingredient.count
    end
    if output and output.kind == "material" and output.retired ~= true and available and #inputs > 0 then
        local needs = {}
        for _, item in ipairs(inputs) do table.insert(needs, itemView(item, cost[item.id])) end
        local recipe = table.freeze({id = output.slug, result = itemView(output, 1),
            ingredientRows = table.freeze(needs), cost = table.freeze(cost), grant = table.freeze({[output.id] = 1})})
        indexed[recipe.id] = recipe
        table.insert(ordered, recipe)
    else
        warn("[game1][cooking] unavailable catalog recipe: " .. row.result)
    end
end

function Book.Resolve(id: any)
    return if type(id) == "string" and #id <= 64 then indexed[id] else nil
end

function Book.List(count: (number) -> number)
    local out, owned = {}, {}
    for _, recipe in ipairs(ordered) do
        local rows = {}
        for _, ingredient in ipairs(recipe.ingredientRows) do
            local itemId = ingredient.itemId
            local quantity = owned[itemId]
            if quantity == nil then quantity = count(itemId); owned[itemId] = quantity end
            local view = table.clone(ingredient)
            view.owned = quantity
            table.insert(rows, view)
        end
        table.insert(out, {id = recipe.id, name = recipe.result.name, nameKey = recipe.result.nameKey,
            result = recipe.result, ingredients = rows})
    end
    return out
end

return table.freeze(Book)
