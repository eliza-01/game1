-- Same reward presentation on desktop and mobile; no inventory authority.
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Feedback = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("FloatingResourceFeedback"))
local Controller = {}
function Controller.Start()
    local remotes = RS:WaitForChild("Game1Remotes", 15)
    local remote = remotes and remotes:WaitForChild("ItemInventoryChanged", 15)
    if not remote or not remote:IsA("RemoteEvent") then
        warn("[game1][inventory] receipt remote unavailable")
        return
    end
    remote.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end
        if payload.full then
            Feedback.Notice("Inventory full")
            return
        end
        if type(payload.deltas) ~= "table" then return end
        local rows = {}
        for _, delta in ipairs(payload.deltas) do
            local item = Catalog.Get(delta.itemId)
            if item then
                table.insert(rows, {label = item.name, amount = delta.amount, icon = item.iconKey})
            end
        end
        if #rows > 0 then Feedback.Show(rows) end
    end)
end
return table.freeze(Controller)
