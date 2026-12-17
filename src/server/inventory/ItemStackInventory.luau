-- Plans all debits against original ownership, then credits into freed slots.
local Inventory = {}

local function orderedIds(entries)
    local ids = {}
    for id in pairs(entries) do table.insert(ids, id) end
    table.sort(ids)
    return ids
end

function Inventory.Create(catalog, maxSlots)
    local owners = {}
    local api = {}

    local function valid(entries)
        if type(entries) ~= "table" then return false end
        for id, quantity in pairs(entries) do
            local item = type(id) == "number" and catalog.Get(id)
            if not item or item.kind ~= "material" or type(quantity) ~= "number"
                or quantity ~= quantity or quantity < 1 or quantity ~= math.floor(quantity)
                or quantity > maxSlots * item.maxStack then return false end
        end
        return true
    end

    local function take(rows, id, remaining)
        for slot = 1, maxSlots do
            local row = rows[slot]
            if row and row.itemId == id then
                local quantity = math.min(row.quantity, remaining)
                row.quantity = row.quantity - quantity
                remaining = remaining - quantity
                if row.quantity == 0 then rows[slot] = nil end
                if remaining == 0 then return true end
            end
        end
        return false
    end

    local function give(rows, id, remaining)
        local limit = catalog.Get(id).maxStack
        for slot = 1, maxSlots do
            local row = rows[slot]
            if row and row.itemId == id then
                local quantity = math.min(remaining, limit - row.quantity)
                row.quantity = row.quantity + quantity
                remaining = remaining - quantity
                if remaining == 0 then return true end
            end
        end
        for slot = 1, maxSlots do
            if not rows[slot] then
                local quantity = math.min(remaining, limit)
                rows[slot] = {slot = slot, itemId = id, quantity = quantity}
                remaining = remaining - quantity
                if remaining == 0 then return true end
            end
        end
        return false
    end

    function api.Apply(changes, existingTransfer)
        local staged = {}
        for owner, change in pairs(changes) do
            if type(change) ~= "table" or not valid(change.take) or not valid(change.give)
                or (next(change.take) == nil and next(change.give) == nil) then
                return false, owner, "invalid_items"
            end
            local rows = {}
            for slot, row in pairs(owners[owner] or {}) do rows[slot] = table.clone(row) end
            for _, id in ipairs(orderedIds(change.take)) do
                if not take(rows, id, change.take[id]) then return false, owner, "insufficient_items" end
            end
            for _, id in ipairs(orderedIds(change.give)) do
                if catalog.Get(id).retired and not existingTransfer then
                    return false, owner, "item_retired"
                end
                if not give(rows, id, change.give[id]) then return false, owner, "inventory_full" end
            end
            staged[owner] = rows
        end
        for owner, rows in pairs(staged) do owners[owner] = rows end
        return true
    end

    function api.Snapshot(owner)
        local rows = {}
        local slots = owners[owner] or {}
        for i = 1, maxSlots do
            if slots[i] then table.insert(rows, table.clone(slots[i])) end
        end
        return rows
    end

    function api.Remove(owner)
        owners[owner] = nil
    end

    return table.freeze(api)
end

return table.freeze(Inventory)
