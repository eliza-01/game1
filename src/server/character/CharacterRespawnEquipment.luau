-- A replacement model carries appearance, not ownership. Re-project the same
-- still-owned unique item, without granting, moving, or trusting an item from the client.
local Server = script.Parent.Parent
local Inventory = Server:WaitForChild("inventory")
local Mode = require(Inventory:WaitForChild("StudioEconomyMode"))
local Session = require(Inventory:WaitForChild("OwnedInventorySession"))
local Weapons = require(Server:WaitForChild("weapon"):WaitForChild("WeaponEquipService"))
local Equipment = {}

function Equipment.Prepare(player, previous, testLoadout): (any?, string?)
    if not Mode.Enabled and testLoadout then return { kind = "test" } end
    if Mode.Enabled or Mode.SessionOwned then
        local id = previous:GetAttribute("EquippedItemInstanceId")
        if type(id) ~= "string" or id == "" then return { kind = "unarmed" } end
        local service = require(Inventory:WaitForChild(if Mode.Enabled then "StudioOwnedInventory" else "ItemInventoryService"))
        local snapshot, problem = service.RespawnSnapshot(player, previous)
        if not snapshot then return nil, problem end
        if not snapshot.instances[id] then return { kind = "unarmed" } end
        return { kind = "owned", id = id, snapshot = snapshot }
    end
    local slug = previous:GetAttribute("EquippedWeaponSlug")
    return { kind = "weapon", slug = if type(slug) == "string" then slug else "" }
end

function Equipment.Apply(character, plan): (boolean, string?)
    if plan.kind == "owned" then
        return Session.Use(character, plan.id, plan.snapshot, Weapons, true)
    elseif plan.kind == "weapon" and plan.slug ~= "" then
        return Weapons.Equip(character, plan.slug, nil, nil, true)
    elseif plan.kind ~= "test" then
        Session.Clear(character, Weapons)
    end
    return true
end

return table.freeze(Equipment)
