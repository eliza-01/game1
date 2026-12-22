-- Authored options are checked again against the actual in-game item catalog.
-- Only this module interprets the option; it neither grants items nor mounts gear.
local Repl = game:GetService("ReplicatedStorage")
local Shared = Repl:WaitForChild("Game1Shared")
local GameOptions = require(Shared:WaitForChild("GameOptions"))
local Starter = {}

local function natural(value: any): boolean
    return type(value) == "number" and value >= 1 and value < 2 ^ 31 and value % 1 == 0
end

function Starter.Plan(catalog, kind, slots): (any?, string?)
    local source = GameOptions.StarterItemsSettings()
    if type(source) ~= "table" or #source > slots then return nil, "invalid_starter_items" end
    for k in pairs(source) do
        if not natural(k) or k > #source then return nil, "invalid_starter_items" end
    end
    local give, equipId = {}, nil
    for i = 1, #source do
        local row = source[i]
        if type(row) ~= "table" or not natural(row.itemId) or not natural(row.quantity)
            or (row.equip ~= nil and type(row.equip) ~= "boolean") then
            return nil, "invalid_starter_items"
        end
        for key in pairs(row) do
            if key ~= "itemId" and key ~= "quantity" and key ~= "equip" then return nil, "invalid_starter_items" end
        end
        if give[row.itemId] then return nil, "invalid_starter_items" end
        local item = catalog.Get(row.itemId)
        if not item or item.retired or (not kind.IsStack(item) and not kind.IsUnique(item)) then
            return nil, "starter_item_unavailable:" .. row.itemId
        end
        if row.equip then
            if equipId or not kind.IsUnique(item) then return nil, "invalid_starter_equip" end
            equipId = row.itemId
        end
        give[row.itemId] = row.quantity
    end
    return table.freeze({give = table.freeze(give), equipId = equipId}), nil
end

return table.freeze(Starter)
