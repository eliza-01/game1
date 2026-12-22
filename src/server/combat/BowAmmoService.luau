-- Routes one synchronous authoritative Release debit to the current owner.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local ItemCatalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Rules = require(Shared:WaitForChild("combat"):WaitForChild("WeaponAmmo"))
local TestAmmo = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("BowTestAmmo"))
local Service = {}
local bow = Rules.ForWeapon("bow")
local ammo = ItemCatalog.GetBySlug(bow.itemSlug)
local inventory
local started = false

function Service.Start()
    if started then return end
    started = true
    if not ammo or ammo.retired or ammo.kind ~= "material" or ammo.subtype ~= "component" then
        warn("[game1][bow-ammo] registered arrows template unavailable")
        return
    end
    local folder = script.Parent.Parent:FindFirstChild("inventory")
    local module = folder and folder:FindFirstChild("ItemInventoryService")
    if not module then return end
    local ok, items = pcall(function()
        local service = require(module)
        if service.ObserveStack(ammo.id, bow.pocketAttribute) then return service end
        return nil
    end)
    if ok then inventory = items
    else warn("[game1][bow-ammo] inventory initialization failed: " .. tostring(items)) end
end

local function use(player, character, debit): (boolean, string?)
    if player.Parent ~= Players or player.Character ~= character
        or not character.Parent or character:GetAttribute("EquippedWeaponType") ~= "bow" then
        return false, Rules.Unavailable
    end
    if TestAmmo.IsTest(player, character) then
        return TestAmmo.Use(player, character, bow.perShot, debit)
    end
    -- Optional PostgreSQL debug owns a separate bag; its bridge has no
    -- synchronous game-action debit. Never touch the legacy/session shadow bag.
    if not inventory then return false, Rules.Unavailable end
    if not debit then
        if inventory.Count(player, ammo.id) < bow.perShot then return false, Rules.Empty end
        return true
    end
    local ok, reason = inventory.Take(player, {[ammo.id] = bow.perShot}, "ammunition")
    if ok then return true end
    return false, if reason == "insufficient_items" then Rules.Empty else Rules.Unavailable
end

function Service.Check(player, character): (boolean, string?)
    return use(player, character, false)
end

function Service.Spend(player, character): (boolean, string?)
    return use(player, character, true)
end

return table.freeze(Service)
