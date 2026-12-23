-- Plans all debits against original ownership, then credits into freed slots.
local Inventory = {}

local function orderedIds(entries)
    local ids = {}
    for id in pairs(entries) do table.insert(ids, id) end
    table.sort(ids)
    return ids
end

function Inventory.Create(catalog, maxSlots, newInstanceId, Kind, qualityAllowed)
    local owners, revisions = {}, {}
    local api = {}

    local function valid(entries, equipment)
        if type(entries) ~= "table" then return false end
        for id, quantity in pairs(entries) do
            local item = type(id) == "number" and catalog.Get(id)
            if not item then return false end
            local gear = equipment and newInstanceId and Kind.IsUnique(item)
            if (not gear and not Kind.IsStack(item)) or type(quantity) ~= "number"
                or quantity ~= quantity or quantity < 1 or quantity ~= math.floor(quantity)
                or quantity > maxSlots * item.maxStack then return false end
        end
        return true
    end

    local function take(rows, id, remaining, canSpend)
        local locked = 0
        for slot = 1, maxSlots do
            local row = rows[slot]
            if row and row.itemId == id then
                if row.instanceId and not (canSpend and canSpend(row.instanceId)) then
                    locked = locked + row.quantity
                else
                    local quantity = math.min(row.quantity, remaining)
                    row.quantity = row.quantity - quantity
                    remaining = remaining - quantity
                    if row.quantity == 0 then rows[slot] = nil end
                    if remaining == 0 then return true end
                end
            end
        end
        return false, locked >= remaining and "owned_items_locked" or "insufficient_items"
    end

    local function give(rows, id, remaining, quality)
        local item = catalog.Get(id)
        if Kind.IsUnique(item) then
            for slot = 1, maxSlots do
                if not rows[slot] then
                    rows[slot] = {slot = slot, itemId = id, quantity = 1, instanceId = newInstanceId()}
                    remaining = remaining - 1
                    if remaining == 0 then return true end
                end
            end
            return false
        end
        local limit = item.maxStack
        for slot = 1, maxSlots do
            local row = rows[slot]
            if row and row.itemId == id and row.quality == quality then
                local quantity = math.min(remaining, limit - row.quantity)
                row.quantity = row.quantity + quantity
                remaining = remaining - quantity
                if remaining == 0 then return true end
            end
        end
        for slot = 1, maxSlots do
            if not rows[slot] then
                local quantity = math.min(remaining, limit)
                rows[slot] = {slot = slot, itemId = id, quantity = quantity, quality = quality}
                remaining = remaining - quantity
                if remaining == 0 then return true end
            end
        end
        return false
    end

    local function transact(changes, existingTransfer, equipmentCredit, canSpend)
        local staged = {}
        for owner, change in pairs(changes) do
            if type(change) ~= "table" or not valid(change.take, canSpend ~= nil) or not valid(change.give, equipmentCredit)
                or (next(change.take) == nil and next(change.give) == nil) then
                return false, owner, "invalid_items"
            end
            local qualities = change.qualities
            if qualities~=nil then
                if type(qualities)~="table" or not qualityAllowed or existingTransfer then return false,owner,"invalid_quality" end
                for id,quality in pairs(qualities) do
                    if not change.give[id] or not qualityAllowed(catalog.Get(id),quality) then return false,owner,"invalid_quality" end
                end
            end
            local rows = {}
            for slot, row in pairs(owners[owner] or {}) do
                -- Generic transfers cannot strip or relabel catch properties.
                if existingTransfer and row.quality~=nil and change.take[row.itemId] then return false,owner,"variant_transfer_unsupported" end
                rows[slot] = table.clone(row)
            end
            for _, id in ipairs(orderedIds(change.take)) do
                local ok, reason = take(rows, id, change.take[id], canSpend)
                if not ok then return false, owner, reason end
            end
            for _, id in ipairs(orderedIds(change.give)) do
                if catalog.Get(id).retired and not existingTransfer then
                    return false, owner, "item_retired"
                end
                if not give(rows, id, change.give[id], qualities and qualities[id]) then return false, owner, "inventory_full" end
            end
            staged[owner] = rows
        end
        for owner, rows in pairs(staged) do
            owners[owner] = rows
            revisions[owner] = (revisions[owner] or 0) + 1
        end
        return true
    end

    function api.Apply(changes, existingTransfer)
        return transact(changes, existingTransfer, false, nil)
    end

    local function authoredExchange(owner, costs, results, canSpend)
        for id in pairs(costs) do
            local item = type(id) == "number" and catalog.Get(id)
            if not item or item.retired then return false, owner, "unpublished_offer" end
        end
        return transact({[owner] = {take = costs, give = results}}, false, true, canSpend)
    end

    function api.Purchase(owner, costs, results, canSpend)
        if type(costs) ~= "table" or next(costs) == nil or type(results) ~= "table" or next(results) == nil then
            return false, owner, "invalid_offer"
        end
        return authoredExchange(owner,costs,results,canSpend)
    end

    -- Quest rewards can mint ordinary owned equipment. Quest debits are
    -- deliberately stack-only until there is general unique-item protection.
    function api.QuestExchange(owner, costs, results)
        if type(costs) ~= "table" or type(results) ~= "table"
            or (next(costs) == nil and next(results) == nil) then return false, owner, "invalid_items" end
        return authoredExchange(owner,costs,results,nil)
    end

    -- Trusted loot credit: one staged batch, with no debits and no client intent.
    function api.GrantLoot(owner, results)
        if type(results) ~= "table" or next(results) == nil then return false, owner, "invalid_items" end
        local exceedsBagCapacity = false
        for id, quantity in pairs(results) do
            local item = type(id) == "number" and catalog.Get(id)
            if not item or (not Kind.IsStack(item) and not (newInstanceId and Kind.IsUnique(item)))
                or type(quantity) ~= "number" or quantity ~= quantity or quantity < 1
                or quantity ~= math.floor(quantity) or quantity > 9999 then return false, owner, "invalid_items" end
            if item.retired then return false, owner, "item_retired" end
            if quantity > maxSlots * item.maxStack then exceedsBagCapacity = true end
        end
        if exceedsBagCapacity then return false, owner, "inventory_full" end
        return authoredExchange(owner, {}, results, nil)
    end

    -- Initial ownership only; one staged batch, never a refill of an existing
    -- bag (even if all its original items were already transferred out).
    function api.InitializeOwner(owner, results)
        if revisions[owner] ~= nil then return false, owner, "inventory_already_initialized" end
        return authoredExchange(owner, {}, results, nil)
    end

    function api.Snapshot(owner)
        local rows = {}
        local slots = owners[owner] or {}
        for i = 1, maxSlots do
            if slots[i] then table.insert(rows, table.clone(slots[i])) end
        end
        return rows
    end

    function api.Count(owner, itemId)
        local count = 0
        for _, row in pairs(owners[owner] or {}) do
            if row.itemId == itemId then count = count + row.quantity end
        end
        return count
    end

    function api.Revision(owner)
        return revisions[owner] or 0
    end

    function api.Remove(owner)
        owners[owner], revisions[owner] = nil, nil
    end

    return table.freeze(api)
end

return table.freeze(Inventory)
