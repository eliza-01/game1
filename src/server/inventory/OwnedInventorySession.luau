--!strict
-- Project the durable rows once. Possession comes from a fresh backend snapshot, never a UI slot.
local RS = game:GetService("ReplicatedStorage")
local Kind = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("OwnershipKind"))
local Session = {}
local EQUIPPED = "EquippedItemInstanceId"
local ARMOR = "EquippedArmorInstanceId"
local function armorService() return require(script.Parent.Parent:WaitForChild("character"):WaitForChild("ArmorEquipService")) end
local function natural(value: any): boolean
    return type(value) == "number" and value >= 1 and value < 2 ^ 31 and value % 1 == 0
end
local function guid(value: any): boolean
    return type(value) == "string" and #value == 36 and value:match("^[%da-f]+%-[%da-f]+%-[%da-f]+%-[%da-f]+%-[%da-f]+$") ~= nil
end

function Session.Project(data: any, catalog: any, weapons: any, capacity: number, qualityAllowed: any?): (any?, string?)
    if type(data) ~= "table" or type(data.items) ~= "table" or #data.items > capacity
        or type(data.revision) ~= "number" or data.revision < 0 or data.revision % 1 ~= 0 then
        return nil, "economy_snapshot_invalid"
    end
    for key in pairs(data.items) do
        if not natural(key) or key > #data.items then return nil, "economy_snapshot_invalid" end
    end
    local rows, instances, slots, visuals = {}, {}, {}, {}
    for _, record in ipairs(data.items) do
        if type(record) ~= "table" or not natural(record.slot) or record.slot > capacity
            or slots[record.slot] or not natural(record.itemId) or not natural(record.quantity) then
            return nil, "economy_snapshot_invalid"
        end
        local item = catalog.Get(record.itemId)
        if not item then return nil, "economy_catalog_outdated" end
        local id = record.instanceId
        local gear = Kind.IsUnique(item)
        if not gear and not Kind.IsStack(item) then return nil, "economy_snapshot_invalid" end
        if gear then
            if not guid(id) or instances[id] or record.quantity ~= 1 then return nil, "economy_snapshot_invalid" end
        elseif id ~= nil or record.quantity > item.maxStack then
            return nil, "economy_snapshot_invalid"
        end
        if record.quality~=nil and (gear or not qualityAllowed or not qualityAllowed(item,record.quality)) then return nil,"economy_snapshot_invalid" end
        local rank=record.upgradeRank
        if rank~=nil and (item.kind~="weapon" or type(rank)~="number" or rank<0 or rank>20 or rank%1~=0) then return nil,"economy_snapshot_invalid" end
        slots[record.slot] = true
        local weapon = visuals[record.itemId]
        if weapon == nil and gear then
            weapon = (if item.kind=="armor" then armorService().ResolveItem(item) else weapons.ResolveItem(item)) or false
            visuals[record.itemId] = weapon
        end
        local usable = weapon ~= false and weapon ~= nil
        local view = {slot = record.slot, itemId = record.itemId, instanceId = id,
            slug = item.slug, name = item.name, iconKey = item.iconKey, quantity = record.quantity,
            kind = item.kind, weaponType = if usable then weapon.weaponType else nil, equippable = usable, quality = record.quality, upgradeRank = if item.kind=="weapon" then rank or 0 else nil}
        if gear then
            instances[id] = {view = view, item = item}
        end
        table.insert(rows, view)
    end
    return {revision = data.revision, items = rows, instances = instances}, nil
end

-- A debug model selection maps to an actual owned item, not an asset grant.
-- Keep the equipped instance when it matches, otherwise choose the first bag slot.
function Session.WeaponInstanceForModel(snapshot: any, slug: string, equipped: string?): string?
    local first: string? = nil
    local slot = math.huge
    for id, row in pairs(snapshot.instances) do
        if row.view.equippable and (row.item.kind == "weapon" or row.item.kind == "tool") and row.item.modelSlug == slug then
            if id == equipped then return id end
            if row.view.slot < slot then first, slot = id, row.view.slot end
        end
    end
    return first
end

function Session.Clear(character: Model, weapons: any)
    weapons.Unequip(character, true)
    character:SetAttribute(EQUIPPED, nil)
end

function Session.Use(character: Model, instanceId: string, snapshot: any, weapons: any, silentAudio: boolean?): (boolean, string?)
    local nextItem = snapshot.instances[instanceId]
    if not nextItem then return false, "item_not_owned" end
    if not nextItem.view.equippable then return false, "item_equipment_unavailable" end
    if nextItem.item.kind=="armor" then
        if character:GetAttribute(ARMOR)==instanceId then return true,nil end
        return armorService().Apply(character,nextItem.item,instanceId)
    end
    local equipped = character:GetAttribute(EQUIPPED)
    if equipped == instanceId and character:GetAttribute("EquippedWeaponSlug") == nextItem.item.modelSlug
        and character:GetAttribute("EquippedWeaponBalanceId") == nextItem.item.balanceId
        and (character:GetAttribute("EquippedWeaponUpgradeRank") or 0)==(nextItem.view.upgradeRank or 0) then return true, nil end
    local ok, applied = pcall(weapons.EquipItem, character, nextItem.item, silentAudio, nextItem.view.upgradeRank)
    if ok and applied then
        character:SetAttribute(EQUIPPED, instanceId)
        return true, nil
    end
    local before = if equipped then snapshot.instances[equipped] else nil
    if before and before.view.equippable then
        local restored, success = pcall(weapons.EquipItem, character, before.item, true, before.view.upgradeRank)
        if restored and success then return false, "equip_failed" end
    end
    Session.Clear(character, weapons)
    return false, "equip_failed"
end

function Session.ClearExpected(character: Model, weapons: any, expected: any): (boolean,string?)
    if expected~=nil and character:GetAttribute(ARMOR)==expected then return armorService().Apply(character,nil,nil) end
    if expected~=nil and character:GetAttribute(EQUIPPED)~=expected then return false,"equipment_changed" end
    Session.Clear(character,weapons)
    return true,nil
end
function Session.Reconcile(character: Model, snapshot: any, weapons: any)
    local equipped = character:GetAttribute(EQUIPPED)
    local row = if equipped then snapshot.instances[equipped] else nil
    if equipped and (not row or not row.view.equippable) then Session.Clear(character, weapons) end
    Session.ReconcileArmor(character,snapshot)
end
function Session.ReconcileArmor(character: Model,snapshot: any)
    local armor=character:GetAttribute(ARMOR)
    local armorRow=armor and snapshot.instances[armor]
    if armor and (not armorRow or not armorRow.view.equippable or armorRow.item.kind~="armor") then armorService().ClearInvalid(character) end
end

return table.freeze(Session)
