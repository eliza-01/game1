-- A shortcut references an inventory slot; it never consumes or copies an item.
local Bindings = {}
function Bindings.Create(config)
    local items, shortcuts = {}, {}
    local self = {}
    local function valid(index, limit)
        return type(index) == "number" and index >= 1 and index <= limit and index == math.floor(index)
    end
    function self.SetItems(rows)
        local previous = table.clone(items)
        local instanceSlots = {}
        table.clear(items)
        for _, row in ipairs(rows) do
            if type(row) == "table" and valid(row.slot, config.InventorySlots)
                and type(row.slug) == "string" and row.slug ~= ""
                and (config.StubLetters[row.weaponType] or (type(row.itemId) == "number"
                    and type(row.quantity) == "number" and row.quantity > 0)) then
                items[row.slot] = row
                if row.instanceId then instanceSlots[row.instanceId] = row.slot end
            end
        end
        for index = 1, config.HotbarSlots do
            local slot = shortcuts[index]
            local old = slot and previous[slot]
            if old and old.instanceId then
                shortcuts[index] = instanceSlots[old.instanceId]
            elseif not items[slot] then shortcuts[index] = nil end
        end
    end
    function self.Item(slot) return items[slot] end
    function self.Bound(index) return shortcuts[index] end
    function self.Assign(index, slot)
        local item = items[slot]
        if not valid(index, config.HotbarSlots) or not valid(slot, config.InventorySlots) or not item then return false end
        if item.instanceId then
            if not item.equippable then return false end
        elseif not config.StubLetters[item.weaponType] then return false end
        shortcuts[index] = slot
        return true
    end
    function self.Move(from, to)
        if not valid(from, config.HotbarSlots) or not valid(to, config.HotbarSlots) or not shortcuts[from] then return false end
        shortcuts[from], shortcuts[to] = shortcuts[to], shortcuts[from]
        return true
    end
    function self.Clear(index)
        if valid(index, config.HotbarSlots) then shortcuts[index] = nil end
    end
    return table.freeze(self)
end
return table.freeze(Bindings)
