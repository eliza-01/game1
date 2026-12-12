-- Pure server-owned material slots. Plan a whole batch before committing any
-- owner, so a failed capacity check cannot duplicate or partially grant loot.
local Inventory = {}
function Inventory.Create(catalog, maxSlots)
    local owners = {}
    local api = {}
    local function plan(owner, id, amount)
        local item = catalog.Get(id)
        if not item or item.kind ~= "material" or type(amount) ~= "number"
            or amount < 1 or amount ~= math.floor(amount) or amount > maxSlots * item.maxStack then return nil end
        local nextRows = {}
        for i, row in pairs(owners[owner] or {}) do nextRows[i] = table.clone(row) end
        local remaining = amount
        for i = 1, maxSlots do
            local row = nextRows[i]
            if row and row.itemId == id then
                local added = math.min(remaining, item.maxStack - row.quantity)
                row.quantity = row.quantity + added
                remaining = remaining - added
            end
        end
        for i = 1, maxSlots do
            if remaining == 0 then break end
            if not nextRows[i] then
                local added = math.min(remaining, item.maxStack)
                nextRows[i] = {slot = i, itemId = id, quantity = added}
                remaining = remaining - added
            end
        end
        if remaining ~= 0 then return nil end
        return nextRows
    end
    function api.GrantBatch(id, awards)
        local changes = {}
        for owner, amount in pairs(awards) do
            local rows = plan(owner, id, amount)
            if not rows then return false, owner end
            changes[owner] = rows
        end
        for owner, rows in pairs(changes) do owners[owner] = rows end
        return true
    end
    function api.Snapshot(owner)
        local rows = {}
        for i = 1, maxSlots do
            local row = (owners[owner] or {})[i]
            if row then table.insert(rows, table.clone(row)) end
        end
        return rows
    end
    function api.Remove(owner) owners[owner] = nil end
    return table.freeze(api)
end
return table.freeze(Inventory)
