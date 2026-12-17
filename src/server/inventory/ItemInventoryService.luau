-- Session-owned materials, independent of temporary equipment selection.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Config = require(Shared:WaitForChild("inventory"):WaitForChild("DevInventoryConfig"))
local StackInventory = require(script.Parent:WaitForChild("ItemStackInventory"))
local slots = Config.InventorySlots - #Config.StarterTypes
local inventory = StackInventory.Create(Catalog, slots)
local Service = {}
local Carry = require(script.Parent:WaitForChild("WoodCarryService"))
local HouseKeys = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("HouseKeys"))
local remote
function Service.Start()
    if remote then return end
    local remotes = RS:FindFirstChild("Game1Remotes")
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = "Game1Remotes"
        remotes.Parent = RS
    end
    remote = remotes:FindFirstChild("ItemInventoryChanged")
    if remote then
        assert(remote:IsA("RemoteEvent"), "Invalid inventory remote")
    else
        remote = Instance.new("RemoteEvent")
        remote.Name = "ItemInventoryChanged"
        remote.Parent = remotes
    end
    local snapshot = remotes:FindFirstChild("GetItemInventory") or Instance.new("RemoteFunction")
    assert(snapshot:IsA("RemoteFunction"), "Invalid inventory snapshot remote")
    snapshot.Name = "GetItemInventory"
    snapshot.OnServerInvoke = function(player)
        return {enabled = true, items = Service.Snapshot(player), keys = Service.KeySnapshot(player)}
    end
    snapshot.Parent = remotes
    Players.PlayerRemoving:Connect(inventory.Remove)
    Carry.Start()
end
function Service.KeySnapshot(player)
    return HouseKeys.Snapshot(player)
end
function Service.Snapshot(player)
    local rows = inventory.Snapshot(player)
    for _, row in ipairs(rows) do
        local item = Catalog.Get(row.itemId)
        row.slot = row.slot + #Config.StarterTypes
        row.slug, row.name, row.iconKey = item.slug, item.name, item.iconKey
    end
    return rows
end
local function apply(changes, showCapacityNotice, existingTransfer)
    if not remote then return false, "inventory_unavailable" end
    if next(changes) == nil then return false, "invalid_items" end
    for player in pairs(changes) do
        if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
            return false, "player_unavailable", player
        end
    end
    local ok, blocked, reason = inventory.Apply(changes, existingTransfer)
    if not ok then
        if showCapacityNotice and reason == "inventory_full" then
            remote:FireClient(blocked, {full = true})
        end
        return false, reason, blocked
    end
    for player, change in pairs(changes) do
        local materials = Service.Snapshot(player)
        local totals = table.clone(change.give)
        for id, amount in pairs(change.take) do
            totals[id] = (totals[id] or 0) - amount
        end
        local deltas = {}
        for id, amount in pairs(totals) do
            if amount ~= 0 then table.insert(deltas, {itemId = id, amount = amount}) end
        end
        table.sort(deltas, function(a, b) return a.itemId < b.itemId end)
        remote:FireClient(player, {materials = materials, deltas = deltas})
        local quantity = 0
        for _, row in ipairs(materials) do
            if row.slug == "wood" then quantity = quantity + row.quantity end
        end
        local updated, err = pcall(Carry.SetCount, player, quantity)
        if not updated then warn("[game1][wood-carry] " .. tostring(err)) end
    end
    return true
end

-- Trusted server callers validate entitlement and consume their own event receipt.
function Service.Grant(player, items)
    return apply({[player] = {take = {}, give = items}})
end

function Service.Take(player, items)
    return apply({[player] = {take = items, give = {}}})
end

function Service.Convert(player, cost, reward)
    return apply({[player] = {take = cost, give = reward}})
end

local function canTrade(items)
    if type(items) ~= "table" then return false end
    for id in pairs(items) do
        local template = type(id) == "number" and Catalog.Get(id)
        if not template or not template.permissions.tradeable then return false end
    end
    return true
end

-- Called after the initiating domain has authenticated both trade offers.
function Service.Exchange(first, second, firstOffer, secondOffer)
    if first == second then return false, "same_player" end
    if not canTrade(firstOffer) or not canTrade(secondOffer) then
        return false, "trade_forbidden"
    end
    return apply({
        [first] = {take = firstOffer, give = secondOffer},
        [second] = {take = secondOffer, give = firstOffer},
    }, false, true)
end

function Service.Transfer(sender, recipient, items)
    return Service.Exchange(sender, recipient, items, {})
end

function Service.GrantBatch(id, awards)
    local changes = {}
    for player, amount in pairs(awards) do
        changes[player] = {take = {}, give = {[id] = amount}}
    end
    return apply(changes, true)
end

return table.freeze(Service)
