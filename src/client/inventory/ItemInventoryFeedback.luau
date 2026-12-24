-- Confirmed quest grants and purchases use the progression overlay.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Rarity = require(Shared:WaitForChild("items"):WaitForChild("ItemRarity"))
local Feedback = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("FloatingResourceFeedback"))
local View = require(script.Parent:WaitForChild("RewardReceiptView"))
local UpgradeSound = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("WeaponUpgradeSound"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Controller = {}
local started = false

local function positive(value)
    return type(value) == "number" and value > 0 and value < math.huge and value % 1 == 0
end

function Controller.Start()
    if started then return end
    started = true
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")
    local remotes = RS:WaitForChild("Game1Remotes", 15)
    local reward = remotes and remotes:WaitForChild("RewardReceipt", 15)
    if not reward or not reward:IsA("RemoteEvent") then
        warn("[game1][reward] receipt remote unavailable")
        return
    end

    local view = View.Create(playerGui)
    UpgradeSound.Warm()
    local leaving
    local lastUpgradeSerial = 0
    local function spend(delta)
        if type(delta) ~= "table" or not positive(delta.itemId) or type(delta.amount) ~= "number"
            or not positive(-delta.amount) then return end
        local item=Catalog.Get(delta.itemId)
        if item then view.Push("item:"..item.slug,item.iconKey,delta.amount,true,
            if type(item.name)=="string" and item.name~="" then item.name else item.slug,Rarity.Color(item)) end
    end
    player.CharacterRemoving:Connect(function(character)
        leaving = character
        view.Clear()
    end)
    reward.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or not payload.character or payload.character == leaving
            or payload.character ~= player.Character then return end
        if payload.source == "upgrade" then
            -- Only a committed server receipt; never play on modal input,
            -- cancellation, rejection or duplicate server delivery.
            if not positive(payload.serial) or payload.serial <= lastUpgradeSerial
                or (payload.outcome ~= "success" and payload.outcome ~= "fail") then return end
            lastUpgradeSerial = payload.serial
            UpgradeSound.Play(payload.outcome)
        end
        if payload.source == "fishing" and payload.outcome == "escaped" then
            view.Notice("notice:fishing_escaped",function()
                return if Language.Current()=="ru-ru" then "Рыба уплыла" else "The fish got away"
            end)
            return
        end
        local large = payload.source == "quest" or payload.source == "purchase" or payload.source == "fishing"
        if positive(payload.gold) then view.Push("currency:gold", "Coins", payload.gold, large, "Gold", Rarity.Color(nil)) end
        for _, delta in ipairs(if type(payload.items)=="table" then payload.items else {}) do
            if type(delta) ~= "table" or not positive(delta.itemId) or not positive(delta.amount) then continue end
            local item = Catalog.Get(delta.itemId)
            if item then view.Push("item:" .. item.slug, item.iconKey, delta.amount, large,
                if type(item.name) == "string" and item.name ~= "" then item.name else item.slug, Rarity.Color(item)) end
        end
        if type(payload.spent)=="table" then for _,delta in ipairs(payload.spent)do spend(delta)end end
    end)

    -- Studio-owned mode only has the common reward channel, not the session inventory event.
    local previous
    local function attachCapacityNotice(remote)
        if previous or remote.Name ~= "ItemInventoryChanged" or not remote:IsA("RemoteEvent") then return end
        previous = remote
        remote.OnClientEvent:Connect(function(payload)
            if type(payload) ~= "table" then return end
            if payload.full then Feedback.Notice("Inventory full") end
            -- Inventory snapshots update counts only. Ordinary expenses arrive
            -- through RewardReceipt; ammunition consumption has no HUD toast.
        end)
    end
    remotes.ChildAdded:Connect(attachCapacityNotice)
    local session = remotes:FindFirstChild("ItemInventoryChanged")
    if session then attachCapacityNotice(session) end
end
return table.freeze(Controller)
