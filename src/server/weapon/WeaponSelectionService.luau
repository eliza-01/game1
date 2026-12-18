--!strict
-- Runtime Playtest weapon chooser. Uses the same authoritative equip solver as
-- Test Loadout, without exposing character respawn/debug remotes to live players.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Config = require(Shared:WaitForChild("weapon"):WaitForChild("WeaponSelectionConfig"))
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local WeaponEquipService = require(script.Parent:WaitForChild("WeaponEquipService"))

local Service = {}
local started = false
local lastChange: {[Player]: number} = {}
local inventory: any = nil

local function remote(parent: Instance, name: string): RemoteFunction
    local existing = parent:FindFirstChild(name)
    if existing then
        assert(existing:IsA("RemoteFunction"), "invalid weapon selection remote: " .. name)
        return existing
    end
    local created = Instance.new("RemoteFunction")
    created.Name = name
    created.Parent = parent
    return created
end

local function catalogFor(player: Player)
    if not Access.ServerAllowed(player) then return {enabled = false, weapons = {}} end
    if not Config.Enabled then return { enabled = false, weapons = {} } end
    local character = player.Character
    local rows = {
        { slug = "", label = "Без оружия", labelRu = "Без оружия", labelEn = "Unarmed", weaponType = "hands" },
    }
    for _, row in ipairs(WeaponEquipService.ListAvailable()) do
        -- The catalog is server-owned; never trust names/slugs sent from UI.
        local russian = tostring(row.nameRu or "")
        table.insert(rows, {
            slug = tostring(row.slug),
            label = if russian ~= "" then russian else tostring(row.nameEn),
            labelRu = if russian ~= "" then russian else tostring(row.nameEn),
            labelEn = tostring(row.nameEn or row.slug),
            weaponType = tostring(row.weaponType or ""),
        })
    end
    return {
        enabled = true,
        weapons = rows,
        selectedWeaponSlug = tostring(character and character:GetAttribute("EquippedWeaponSlug") or ""),
    }
end

local function selectWeapon(player: Player, request: any, ownedSlot: boolean?)
    if not Access.ServerAllowed(player) then return {ok = false, error = "Developer debug access denied"} end
    if player:GetAttribute("Game1GameplayTestActive") == true then return {ok=false,error="Use Gameplay Test"} end
    if not Config.Enabled then return { ok = false, error = "Выбор оружия отключён" } end
    if typeof(request) ~= "string" or #request > 80 then
        return { ok = false, error = "Некорректный ID оружия" }
    end
    local now = os.clock()
    local cooldown = ownedSlot and Config.HotbarCooldownSeconds or Config.CooldownSeconds
    local remaining = cooldown - (now - (lastChange[player] or -math.huge))
    if remaining > 0 then
        return { ok = false, error = "Слишком частая смена оружия", retryAfter = ownedSlot and remaining or nil }
    end
    lastChange[player] = now
    local character = player.Character
    if not character or character.Parent == nil or tostring(character:GetAttribute("LifeState") or "Alive") ~= "Alive" then
        return { ok = false, error = "Персонаж ещё не готов" }
    end
    if character:GetAttribute("AttackEndsAt") ~= nil then return {ok=false,error="Finish current attack first"} end
    local slug = string.lower(request)
    if slug ~= "" then
        local row = WeaponEquipService.GetAvailable(slug)
        if not row or not tonumber(row.modelAssetId) then
            return { ok = false, error = "Оружие не опубликовано" }
        end
    end
    local previous = tostring(character:GetAttribute("EquippedWeaponSlug") or "")
    -- The inventory resolves the slot on the server before entering this transaction.
    -- Reusing an already equipped shortcut must not clone the weapon or play audio.
    if ownedSlot and previous == slug then return {ok = true, selectedWeaponSlug = slug} end
    local success, ok, reason = pcall(function()
        if slug == "" then
            WeaponEquipService.Unequip(character)
            return true, nil
        end
        return WeaponEquipService.Equip(character, slug)
    end)
    if not success or not ok then
        -- Equip() can clear the old weapon on failure. Restore it if possible.
        local restored, restoreOk, restoreReason = pcall(function()
            if previous ~= "" then
                return WeaponEquipService.Equip(character, previous, nil, nil, true)
            end
            WeaponEquipService.Unequip(character, true)
            return true, nil
        end)
        if not restored or not restoreOk then
            local detail = tostring(restoreOk)
            if restored then detail = tostring(restoreReason) end
            warn("[game1][weapon] equipment rollback failed: " .. detail)
            return {ok=false,error="Equipment change and rollback failed; reselect weapon"}
        end
        return { ok = false, error = if success then tostring(reason or "Оружие недоступно")
            else "Не удалось применить оружие" }
    end
    player:SetAttribute("SelectedWeaponSlug", slug)
    player:SetAttribute("Game1PlaytestWeaponChosen", true)
    character:SetAttribute("WeaponLoadoutSource", "playtest-selector")
    return { ok = true, selectedWeaponSlug = slug }
end

function Service.Start()
    if started or not Config.Enabled or not Access.ServerEnabled() then return end
    started = true
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes")
    remote(remotes, "GetWeaponSelectionCatalog").OnServerInvoke = catalogFor
    remote(remotes, "SelectWeapon").OnServerInvoke = function(player, request)
        return selectWeapon(player, request) -- never accept the internal ownedSlot flag from the client
    end
    Players.PlayerRemoving:Connect(function(player)
        lastChange[player] = nil
        if inventory then inventory.Remove(player) end
    end)
end

-- Optional DEV feature: server-owned script instances already exist at Play
-- startup. Never yield indefinitely for a missing Rojo-managed folder.
function Service.StartInventory()
    if inventory or not Config.Enabled or not Access.ServerEnabled() then return end
    local sharedFolder = Shared:FindFirstChild("inventory")
    local configModule = assert(sharedFolder and sharedFolder:FindFirstChild("DevInventoryConfig"),
        "missing Game1Shared.inventory.DevInventoryConfig; stop Play and check Rojo Sync")
    local InventoryConfig = require(configModule)
    if not InventoryConfig.Enabled then return end
    local serverFolder = script.Parent.Parent:FindFirstChild("inventory")
    local sessionModule = assert(serverFolder and serverFolder:FindFirstChild("DevInventorySession"),
        "missing Game1Server.inventory.DevInventorySession; stop Play and check Rojo Sync")
    local InventorySession = require(sessionModule)
    local materialModule = serverFolder:FindFirstChild("ItemInventoryService")
    local materials = materialModule and require(materialModule)
    local remotes = assert(ReplicatedStorage:FindFirstChild("Game1Remotes"), "weapon selection remotes unavailable")
    inventory = InventorySession.Create(InventoryConfig, WeaponEquipService)
    local function grant(player)
        if Access.ServerAllowed(player) then inventory.Grant(player) end
    end
    Players.PlayerAdded:Connect(grant)
    for _, player in ipairs(Players:GetPlayers()) do grant(player) end
    remote(remotes, "GetDevInventory").OnServerInvoke = function(player)
        if not Access.ServerAllowed(player) then return {enabled = false, items = {}} end
        grant(player) -- covers authorization arriving after PlayerAdded
        local rows = inventory.Snapshot(player)
        if materials then
            for _, row in ipairs(materials.Snapshot(player)) do table.insert(rows, row) end
        end
        return {enabled = true, items = rows, keys = if materials then materials.KeySnapshot(player) else {},
            revision = if materials then materials.Revision(player) else 0}
    end
    remote(remotes, "UseDevInventoryItem").OnServerInvoke = function(player, slot, expectedCharacter, expectedEquipped)
        if not Access.ServerAllowed(player) then return {ok = false, error = "Developer debug access denied"} end
        local character = player.Character
        if expectedCharacter ~= nil and expectedCharacter ~= character then
            return {ok = false, error = "character_unavailable"}
        end
        if slot == "" then
            if expectedEquipped ~= nil and (not character or character:GetAttribute("EquippedWeaponSlug") ~= expectedEquipped) then
                return {ok = false, error = "equipment_changed"}
            end
            return selectWeapon(player, "", true)
        end
        local item = inventory.Resolve(player, slot)
        if not item then return {ok = false, error = "Inventory slot is empty or invalid"} end
        return selectWeapon(player, item.slug, true)
    end
end

return table.freeze(Service)
