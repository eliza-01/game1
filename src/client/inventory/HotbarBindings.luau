-- Shortcuts reference owned rows; slot compaction must not retarget a bind.
local Bindings = {}
function Bindings.Create(config)
    local items, shortcuts = {}, {}
    local self = {}
    local function valid(index, limit)
        return type(index) == "number" and index >= 1 and index <= limit and index == math.floor(index)
    end
    local function identity(item)
        return item and (item.instanceId or item.itemId or item.slug)
    end
    function self.Find(value, preferred)
        local item = preferred and items[preferred]
        if value == nil or identity(item) == value then return item end
        for slot = 1, config.InventorySlots do
            local row = items[slot]
            if identity(row) == value then return row end
        end
        return nil
    end
    function self.SetItems(rows)
        local previous = table.clone(items)
        table.clear(items)
        for _, row in ipairs(rows) do
            if type(row) == "table" and valid(row.slot, config.InventorySlots)
                and type(row.slug) == "string" and row.slug ~= ""
                and (config.StubLetters[row.weaponType] or (type(row.itemId) == "number"
                    and type(row.quantity) == "number" and row.quantity > 0)) then
                items[row.slot] = row
            end
        end
        for index = 1, config.HotbarSlots do
            local slot = shortcuts[index]
            local old = slot and previous[slot]
            local fresh = old and self.Find(identity(old), slot)
            shortcuts[index] = fresh and fresh.slot
        end
    end
    function self.Item(slot) return items[slot] end
    function self.Bound(index) return shortcuts[index] end
    function self.Assign(index, slot)
        local item = items[slot]
        if not valid(index, config.HotbarSlots) or not valid(slot, config.InventorySlots) or not item then return false end
        if not item.consumable then
            if item.instanceId then
                if not item.equippable then return false end
            elseif not config.StubLetters[item.weaponType] then return false end
        end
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
