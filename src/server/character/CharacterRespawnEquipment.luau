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
        local armor=previous:GetAttribute("EquippedArmorInstanceId")
        if (type(id)~="string" or id=="") and (type(armor)~="string" or armor=="") then return {kind="unarmed"} end
        local service = require(Inventory:WaitForChild(if Mode.Enabled then "StudioOwnedInventory" else "ItemInventoryService"))
        local snapshot, problem = service.RespawnSnapshot(player, previous)
        if not snapshot then return nil, problem end
        return {kind="owned",id=if id and snapshot.instances[id] then id else nil,armor=if armor and snapshot.instances[armor] and snapshot.instances[armor].view.equippable then armor else nil,snapshot=snapshot}
    end
    local slug = previous:GetAttribute("EquippedWeaponSlug")
    return { kind = "weapon", slug = if type(slug) == "string" then slug else "" }
end

function Equipment.Apply(character, plan): (boolean, string?)
    if plan.kind == "owned" then
        if plan.id then
            local ok,reason=Session.Use(character,plan.id,plan.snapshot,Weapons,true)
            if not ok then return false,reason end
        else
            -- A removed weapon (or armor-only loadout) must publish the canonical hands state.
            Session.Clear(character, Weapons)
        end
        if plan.armor then
            local ok,reason=Session.Use(character,plan.armor,plan.snapshot,Weapons,true)
            if not ok then warn("[game1][armor] respawn uses default outfit:",reason) end
        end
        return true
    elseif plan.kind == "weapon" and plan.slug ~= "" then
        return Weapons.Equip(character, plan.slug, nil, nil, true)
    elseif plan.kind ~= "test" then
        Session.Clear(character, Weapons)
    end
    return true
end

return table.freeze(Equipment)
