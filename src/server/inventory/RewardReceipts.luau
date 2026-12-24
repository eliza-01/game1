--!strict
-- Presentation only: confirmed grants and authoritative non-grant outcomes.
local Players = game:GetService("Players")
local Rewards = {}
local remote: RemoteEvent?

export type Delta = {itemId: number, amount: number}
export type UpgradeResult = {success: boolean, serial: number}

function Rewards.Start(folder: Instance)
    if remote then return end
    local current = folder:FindFirstChild("RewardReceipt")
    if current and current:IsA("RemoteEvent") then
        remote = current
        return
    end
    if current then
        warn("[game1][reward] invalid RewardReceipt remote")
        return
    end
    local event = Instance.new("RemoteEvent")
    event.Name = "RewardReceipt"
    event.Parent = folder
    remote = event
end

function Rewards.Deltas(take: {[number]: number}, give: {[number]: number}): {Delta}
    local amounts = table.clone(give)
    for id, quantity in pairs(take) do
        amounts[id] = (amounts[id] or 0) - quantity
    end
    local deltas: {Delta} = {}
    for id, amount in pairs(amounts) do
        if amount ~= 0 then table.insert(deltas, {itemId = id, amount = amount}) end
    end
    table.sort(deltas, function(a, b) return a.itemId < b.itemId end)
    return deltas
end

function Rewards.Items(player: Player, deltas: {Delta}, expectedCharacter: Model?, source: string?, upgrade: UpgradeResult?)
    local character = player.Character
    local event = remote
    if not event or not character or player.Parent ~= Players
        or (expectedCharacter and character ~= expectedCharacter) then return end

    local gains: {Delta} = {}
    local spends: {Delta} = {}
    for _, delta in ipairs(deltas) do
        if delta.amount > 0 then table.insert(gains, delta)
        elseif delta.amount < 0 then table.insert(spends, delta) end
    end
    if #gains > 0 or #spends > 0 then
        if source == "upgrade" and upgrade then
            -- The same committed debit receipt carries exactly one outcome, even
            -- if the player has already dismissed the upgrade modal.
            event:FireClient(player, {character = character, items = gains, spent = spends,
                source = "upgrade", outcome = if upgrade.success then "success" else "fail", serial = upgrade.serial})
        else
            event:FireClient(player, {character = character, items = gains, spent = spends,
                source = if source == "quest" or source == "purchase" or source == "fishing" then source else nil})
        end
    end
end

-- An unsuccessful completed cast is not an inventory mutation or a reward.
function Rewards.FishingMiss(player: Player, expectedCharacter: Model)
    local event = remote
    if not event or player.Parent ~= Players or player.Character ~= expectedCharacter then return end
    event:FireClient(player, {character=expectedCharacter, source="fishing", outcome="escaped"})
end

function Rewards.Gold(character: Model, amount: number, source: string?)
    local event = remote
    if not event or amount <= 0 then return end
    local player = Players:GetPlayerFromCharacter(character)
    if not player or player.Character ~= character or player.Parent ~= Players then return end
    event:FireClient(player, {character = character, gold = amount, source = if source == "quest" then "quest" else nil})
end

return table.freeze(Rewards)
