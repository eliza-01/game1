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
    Players.PlayerRemoving:Connect(inventory.Remove)
    Carry.Start()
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
function Service.GrantBatch(id, awards)
    if not remote then return false end
    for player in pairs(awards) do
        if player.Parent ~= Players then return false end
    end
    local ok, blocked = inventory.GrantBatch(id, awards)
    if not ok then
        if blocked and blocked.Parent == Players then
            remote:FireClient(blocked, {full=true})
        end
        return false
    end
    for player, amount in pairs(awards) do
        local materials=Service.Snapshot(player)
        remote:FireClient(player, {itemId=id, amount=amount, materials=materials})
        local quantity=0
        for _, row in ipairs(materials) do if row.slug=="wood" then quantity=quantity+row.quantity end end
        -- Visual errors must never roll back an already committed inventory grant.
        local ok,err=pcall(Carry.SetCount,player,quantity)
        if not ok then warn("[game1][wood-carry] "..tostring(err)) end
    end
    return true
end
return table.freeze(Service)
