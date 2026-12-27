-- One bag per selected character. Restore preserves stable unique IDs and fish quality.
-- Legacy profile gold is migrated once into the canonical Gold item.
local Profile = {}
function Profile.Prepare(inventory, player, record, starter, goldId)
    local saved = record.gameplayInventory
    if saved ~= nil then
        if type(saved) ~= "table" or saved.schemaVersion ~= 1 or type(saved.items) ~= "table"
            or (saved.equippedInstanceId ~= nil and type(saved.equippedInstanceId) ~= "string")
            or (saved.equippedArmorInstanceId ~= nil and type(saved.equippedArmorInstanceId) ~= "string") then
            return false, "inventory_save_invalid"
        end
        local ok, reason = inventory.Restore(player, saved.items)
        return ok, reason, saved.equippedInstanceId, nil, saved.equippedArmorInstanceId
    end
    -- Stage in an isolated token; a full or invalid starter bag never clears
    -- the previous character's bag or consumes a migration receipt.
    local temporary = {}
    local give = table.clone(starter.give)
    local oldGold = record.gold or 0
    if type(oldGold) ~= "number" or oldGold % 1 ~= 0 or oldGold < 0 then return false, "invalid_profile_gold" end
    if oldGold > 0 then give[goldId] = (give[goldId] or 0) + oldGold end
    if next(give) ~= nil then
        local ok, _, reason = inventory.InitializeOwner(temporary, give)
        if not ok then inventory.Remove(temporary); return false, reason end
    end
    local rows = inventory.Snapshot(temporary)
    inventory.Remove(temporary)
    local ok, reason = inventory.Restore(player, rows)
    if not ok then return false, reason end
    local equipped
    if starter.equipId then
        for _, row in ipairs(rows) do
            if row.itemId == starter.equipId then equipped = row.instanceId; break end
        end
    end
    Profile.Capture(inventory,player,record,goldId,equipped)
    return true,nil,equipped,{take={},give=give}
end
function Profile.Capture(inventory, player, record, goldId, equipped, equippedArmor)
    record.gameplayInventory = {schemaVersion=1,items=inventory.Snapshot(player),equippedInstanceId=equipped,equippedArmorInstanceId=equippedArmor}
    -- This field is a read-only roster projection; in the world the bag owns gold.
    record.gold = inventory.Count(player,goldId)
end
return table.freeze(Profile)
