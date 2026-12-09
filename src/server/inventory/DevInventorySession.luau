-- Server-owned fixed starter slots. No character instances, replication loop,
-- or account persistence. The existing equip service owns all weapon behavior.
local Session = {}

function Session.Create(config, weapons)
    local starter = {}
    for slot, kind in ipairs(config.StarterTypes) do
        local slug = weapons.TestModel(kind)
        local row = slug and weapons.GetAvailable(slug)
        if row and row.weaponType == kind and tonumber(row.modelAssetId) then
            starter[slot] = table.freeze({slot = slot, slug = slug, weaponType = kind})
        else
            warn("[game1][dev-inventory] missing playable starter: " .. kind)
        end
    end
    local owners = {}
    local inventory = {}
    function inventory.Grant(player)
        if not owners[player] then owners[player] = table.clone(starter) end
    end
    function inventory.Snapshot(player)
        local rows = {}
        local items = owners[player]
        if items then
            for slot = 1, config.InventorySlots do
                if items[slot] then table.insert(rows, table.clone(items[slot])) end
            end
        end
        return rows
    end
    function inventory.Resolve(player, slot)
        if type(slot) ~= "number" or slot < 1 or slot > config.InventorySlots or slot ~= math.floor(slot) then return nil end
        local items = owners[player]
        return items and items[slot]
    end
    function inventory.Remove(player)
        owners[player] = nil
    end
    return table.freeze(inventory)
end

return table.freeze(Session)
