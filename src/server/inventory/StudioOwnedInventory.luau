--!strict
-- Reuses the item inventory UI in an explicit Studio mode; no legacy slots in this mode.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Items = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Config = require(Shared:WaitForChild("inventory"):WaitForChild("DevInventoryConfig"))
local Weapons = require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponEquipService"))
local Mode = require(script.Parent:WaitForChild("StudioEconomyMode"))
local Http = require(script.Parent:WaitForChild("StudioEconomyHttp"))
local Session = require(script.Parent:WaitForChild("OwnedInventorySession"))
local Studio = {}
local started = false
local inFlight: {[Player]: boolean} = {}
local last: {[Player]: number} = {}
local MIN_INTERVAL = 0.35

local function load(player: Player, character: Model, reconcile: boolean?): (any?, string?)
    if not Mode.Enabled or player.Parent ~= Players or player.Character ~= character then
        return nil, "character_unavailable"
    end
    local owner = Mode.Owner(character)
    if not owner then return nil, "persistent_profile_required" end
    if inFlight[player] then return nil, "economy_busy" end
    local now = os.clock()
    if now - (last[player] or -math.huge) < MIN_INTERVAL then return nil, "economy_busy" end
    inFlight[player], last[player] = true, now
    local ok, data, problem = pcall(Http.Snapshot, owner)
    inFlight[player] = nil
    if player.Parent ~= Players or player.Character ~= character then return nil, "character_changed" end
    if not ok then return nil, "economy_unavailable" end
    if not data then return nil, problem end
    local snapshot, invalid = Session.Project(data, Items, Weapons, Config.InventorySlots)
    if snapshot and reconcile ~= false then Session.Reconcile(character, snapshot, Weapons) end
    return snapshot, invalid
end

function Studio.RespawnSnapshot(player: Player, previous: Model): (any?, string?)
    -- Fresh authority; never modify the corpse if a revive is cancelled.
    return load(player, previous, false)
end

-- Trusted debug model picker: the PG snapshot is loaded once, then the same
-- ownership/identity checks and equipment operations as the inventory apply.
function Studio.EquipWeaponByModel(player: Player, character: Model, slug: string): (boolean,string?)
    if not Mode.Enabled or player.Parent ~= Players or player.Character ~= character or not Mode.Owner(character)
        or character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("AttackEndsAt") ~= nil then
        return false,"character_unavailable"
    end
    local expected=character:GetAttribute("EquippedItemInstanceId")
    if slug=="" then
        if inFlight[player] then return false,"economy_busy" end
        return Session.ClearExpected(character,Weapons,expected)
    end
    local snapshot,reason=load(player,character)
    if not snapshot then return false,reason end
    if player.Character~=character or character:GetAttribute("LifeState")~="Alive" or character:GetAttribute("AttackEndsAt")~=nil
        or character:GetAttribute("EquippedItemInstanceId")~=expected then return false,"character_unavailable" end
    local id=Session.WeaponInstanceForModel(snapshot,slug,expected)
    if not id then return false,"item_not_owned" end
    return Session.Use(character,id,snapshot,Weapons)
end

local function remote(folder: Instance, name: string, handler: (Player, ...any) -> any)
    local item = Instance.new("RemoteFunction")
    item.Name = name
    item:SetAttribute("InventoryMode", "studio_owned")
    item.OnServerInvoke = handler
    item.Parent = folder
end

function Studio.Start(folder: Instance, keys: (Player) -> any)
    if started or not Mode.Enabled then return end
    started = true
    remote(folder, "UseOwnedInventoryItem", function(player, instanceId, expectedCharacter, expectedEquipped)
        local character = player.Character
        if not character or (expectedCharacter ~= nil and expectedCharacter ~= character)
            or player.Parent ~= Players or not Mode.Owner(character)
            or character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("AttackEndsAt") ~= nil then
            return {ok = false, error = "character_unavailable"}
        end
        if type(instanceId) ~= "string" or #instanceId > 36 then return {ok = false, error = "invalid_item"} end
        if instanceId == "" then
            if inFlight[player] then return {ok = false, error = "economy_busy"} end
            local ok,reason=Session.ClearExpected(character,Weapons,expectedEquipped)
            return {ok=ok,error=reason}
        end
        local snapshot, problem = load(player, character)
        if not snapshot then return {ok = false, error = problem} end
        if character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("AttackEndsAt") ~= nil then
            return {ok = false, error = "character_unavailable"}
        end
        local accepted, failure = Session.Use(character, instanceId, snapshot, Weapons)
        return {ok = accepted, error = failure}
    end)
    remote(folder, "GetItemInventory", function(player)
        local character = player.Character
        local snapshot, reason
        if character then snapshot, reason = load(player, character) end
        return {enabled = true, ready = snapshot ~= nil, reason = if snapshot then nil else reason or "character_unavailable",
            items = if snapshot then snapshot.items else {}, keys = keys(player)}
    end)
    Players.PlayerRemoving:Connect(function(player) inFlight[player], last[player] = nil, nil end)
end

return table.freeze(Studio)
