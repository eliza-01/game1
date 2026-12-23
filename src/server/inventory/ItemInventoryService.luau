-- Transient inventory: stack and unique purchases use the same staged transaction.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Kind = require(Shared:WaitForChild("items"):WaitForChild("OwnershipKind"))
local Config = require(Shared:WaitForChild("inventory"):WaitForChild("DevInventoryConfig"))
local StackInventory = require(script.Parent:WaitForChild("ItemStackInventory"))
local StudioEconomyMode = require(script.Parent:WaitForChild("StudioEconomyMode"))
local sessionOwned = StudioEconomyMode.SessionOwned == true
local sessionGoldId = StudioEconomyMode.SessionGoldItemId
local slots = Config.InventorySlots - (if sessionOwned then 0 else #Config.StarterTypes)
local Http = if sessionOwned then game:GetService("HttpService") else nil
local Session = if sessionOwned then require(script.Parent:WaitForChild("OwnedInventorySession")) else nil
local Weapons = if sessionOwned then require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponEquipService")) else nil
-- A stack currency in the template projection is not a second balance for roster/PG sessions.
local sessionCatalog = {Get = function(id)
    local item = Catalog.Get(id)
    if item and item.kind == "currency" and not sessionGoldId then return nil end
    return item
end}
local function qualityAllowed(item,quality)
    return require(Shared:WaitForChild("fishing"):WaitForChild("FishQuality")).Valid(item,quality)
end
local inventory = StackInventory.Create(sessionCatalog, slots, if Http then function() return Http:GenerateGUID(false) end else nil, Kind, qualityAllowed)
local Service = {}
local Order = require(script.Parent.Parent:WaitForChild("ServerEventOrder"))
local committed = Instance.new("BindableEvent")
Service.Committed = committed.Event
local Rewards = require(script.Parent:WaitForChild("RewardReceipts"))
local Consumable = require(script.Parent:WaitForChild("ConsumableUse"))
local Healing = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterHealing"))
local started = false
local lastUse, lastEquip = {}, {}
local Carry = require(script.Parent:WaitForChild("WoodCarryService"))
local HouseKeys = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("HouseKeys"))
local remote
local stackAttributes = {}
local stackObserversBound = false
local starterPlan, starterProblem, starterParsed
local function ownedSnapshot(player)
    return Session.Project({revision = inventory.Revision(player), items = inventory.Snapshot(player)}, Catalog, Weapons, slots, qualityAllowed)
end

-- Only the successful world-entry gateway calls this for a newly built rig,
-- before assigning Player.Character. The regular ownership transaction is
-- authoritative; mounting is optional presentation of the new owned instance.
function Service.PrepareStarter(player, character)
    if not sessionOwned or player.Parent ~= Players or player.Character or character.Parent
        or player:GetAttribute("Game1GameplayTestActive") == true then return nil end
    local gameOptions = require(Shared:WaitForChild("GameOptions"))
    if gameOptions.CharacterCreationSettings().enabled then return nil end
    if not starterParsed then
        local starter = require(script.Parent:WaitForChild("StarterItems"))
        starterPlan, starterProblem = starter.Plan(sessionCatalog, Kind, slots)
        starterParsed = true
    end
    if not starterPlan then return nil, starterProblem end
    if next(starterPlan.give) == nil then return nil end
    if not remote then return nil, "inventory_unavailable" end
    local ok, _, problem = inventory.InitializeOwner(player, starterPlan.give)
    if not ok then
        return nil, if problem == "inventory_already_initialized" then nil else problem
    end
    local change = {take = {}, give = starterPlan.give}
    if not starterPlan.equipId then return change end
    local view, viewProblem = ownedSnapshot(player)
    if not view then return change, viewProblem end
    for _, row in ipairs(view.items) do
        if row.itemId == starterPlan.equipId then
            local equipped, equipProblem = Session.Use(character, row.instanceId, view, Weapons, true)
            return change, if equipped then nil else equipProblem
        end
    end
    return change, "starter_equip_missing"
end

-- Only the server-side respawn flow can read this for its current corpse.
function Service.RespawnSnapshot(player, previous)
    if not sessionOwned or player.Parent ~= Players or player.Character ~= previous then
        return nil, "character_unavailable"
    end
    return ownedSnapshot(player)
end

-- Trusted server callers and the inventory RemoteFunction share one owner/identity gate.
function Service.EquipOwnedItem(player, character, instanceId, expectedEquipped)
    if not sessionOwned or player.Parent ~= Players or not character or player.Character ~= character or not character.Parent
        or character:GetAttribute("LifeState") ~= "Alive" or character:GetAttribute("AttackEndsAt") ~= nil
        or player:GetAttribute("Game1GameplayTestActive") == true then
        return false, "character_unavailable"
    end
    if type(instanceId) ~= "string" or #instanceId > 36 then return false, "invalid_item" end
    local now = os.clock()
    local wait = .10 - (now - (lastEquip[player] or -math.huge))
    if wait > 0 then return false, "economy_busy", wait end
    lastEquip[player] = now
    if instanceId == "" then
        if expectedEquipped ~= nil and character:GetAttribute("EquippedItemInstanceId") ~= expectedEquipped then
            return false, "equipment_changed"
        end
        Session.Clear(character, Weapons)
        return true
    end
    local view, reason = ownedSnapshot(player)
    if not view then return false, reason end
    return Session.Use(character, instanceId, view, Weapons)
end

local function bindEquip(remotes)
    local use = Instance.new("RemoteFunction")
    use.Name = "UseOwnedInventoryItem"
    use.OnServerInvoke = function(player, instanceId, expectedCharacter, expectedEquipped)
        local ok, failure, retry = Service.EquipOwnedItem(player, expectedCharacter, instanceId, expectedEquipped)
        return {ok = ok, error = failure, retryAfter = retry}
    end
    use.Parent = remotes
end

function Service.Start()
    if started then return end
    started = true
    local remotes = RS:FindFirstChild("Game1Remotes")
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = "Game1Remotes"
        remotes.Parent = RS
    end
    Rewards.Start(remotes)
    if StudioEconomyMode.Enabled then
        require(script.Parent:WaitForChild("StudioOwnedInventory")).Start(remotes, Service.KeySnapshot)
        return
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
    if sessionOwned then
        snapshot:SetAttribute("InventoryMode", "session_owned")
        bindEquip(remotes)
    end
    snapshot.OnServerInvoke = function(player)
        local items, reason = Service.Snapshot(player)
        return {enabled = true, ready = items ~= nil, reason = reason, items = items or {},
            keys = Service.KeySnapshot(player), revision = Service.Revision(player)}
    end
    snapshot.Parent = remotes
    local consume = remotes:FindFirstChild("ConsumeInventoryItem") or Instance.new("RemoteFunction")
    assert(consume:IsA("RemoteFunction"), "Invalid consume inventory remote")
    consume.Name = "ConsumeInventoryItem"
    consume.OnServerInvoke = function(player, itemId, revision, expectedCharacter)
        local character = player.Character
        if not character or character ~= expectedCharacter or not character.Parent or character:GetAttribute("LifeState") ~= "Alive"
            or character:GetAttribute("AttackEndsAt") ~= nil or player.Parent ~= Players then
            return {ok = false, error = "character_unavailable"}
        end
        local now = os.clock()
        if now - (lastUse[player] or -math.huge) < 0.25 then return {ok = false, error = "inventory_busy"} end
        lastUse[player] = now
        if type(itemId) ~= "number" or itemId < 1 or itemId >= 2 ^ 31 or itemId % 1 ~= 0 then
            return {ok = false, error = "item_unusable"}
        end
        if revision ~= inventory.Revision(player) then
            return {ok = false, error = "inventory_changed"}
        end
        local change = {take = {[itemId] = 1}, give = {}}
        local ok, reason = Consumable.Apply(Catalog.Get(itemId), character, Healing, function()
            local taken, _, failure = inventory.Apply({[player] = change})
            return taken, failure
        end)
        if ok then Service.Notify(player, change) end
        return {ok = ok, error = reason}
    end
    consume.Parent = remotes
    Players.PlayerRemoving:Connect(function(player)
        inventory.Remove(player)
        lastUse[player], lastEquip[player] = nil, nil
    end)
    Carry.Start()
end
function Service.KeySnapshot(player)
    return HouseKeys.Snapshot(player)
end
function Service.Revision(player)
    return inventory.Revision(player)
end

-- Studio's optional PostgreSQL path has no generic world mutation contract.
function Service.IsTransactionalAvailable()
    return remote ~= nil
end

function Service.Count(player, itemId)
    return inventory.Count(player, itemId)
end

-- Trusted server consumers may mirror the count of an ordinary stack for
-- read-only UI prediction. The authoritative transaction never reads it back.
function Service.ObserveStack(itemId, attribute)
    if not remote or not Kind.IsStack(sessionCatalog.Get(itemId)) then return false end
    local existing = stackAttributes[itemId]
    if existing then return existing == attribute end
    stackAttributes[itemId] = attribute
    if not stackObserversBound then
        stackObserversBound = true
        Players.PlayerAdded:Connect(function(player)
            for id, name in pairs(stackAttributes) do player:SetAttribute(name, inventory.Count(player, id)) end
        end)
    end
    for _, player in ipairs(Players:GetPlayers()) do
        player:SetAttribute(attribute, inventory.Count(player, itemId))
    end
    return true
end

function Service.Snapshot(player)
    if sessionOwned then
        local view, reason = ownedSnapshot(player)
        if not view then return nil, reason end
        for _, row in ipairs(view.items) do row.consumable = Consumable.Resolve(Catalog.Get(row.itemId)) ~= nil end
        return view.items
    end
    local rows = inventory.Snapshot(player)
    for _, row in ipairs(rows) do
        local item = Catalog.Get(row.itemId)
        row.slot = row.slot + #Config.StarterTypes
        row.slug, row.name, row.iconKey = item.slug, item.name, item.iconKey
        row.consumable = Consumable.Resolve(item) ~= nil
    end
    return rows
end
function Service.Notify(player, change, receiptSource)
    local character = player.Character
    if sessionGoldId and character and character:GetAttribute("Game1SessionGoldMirror") == true
        and ((change.take and change.take[sessionGoldId]) or (change.give and change.give[sessionGoldId])) then
        character:SetAttribute("Gold", inventory.Count(player, sessionGoldId))
    end
    for id, name in pairs(stackAttributes) do
        if (change.take and change.take[id]) or (change.give and change.give[id]) then
            player:SetAttribute(name, inventory.Count(player, id))
        end
    end
    local materials = Service.Snapshot(player) or {}
    local ammoDebit = receiptSource == "ammunition"
    local deltas = if ammoDebit then nil else Rewards.Deltas(change.take, change.give)
    remote:FireClient(player, {items = if sessionOwned then materials else nil,
        materials = if not sessionOwned then materials else nil, deltas = deltas, revision = inventory.Revision(player)})
    if ammoDebit then return end -- no loot/toast or wood-carry refresh per shot
    if receiptSource ~= "starter" then Rewards.Items(player, deltas, character, receiptSource) end
    local quantity = 0
    for _, row in ipairs(materials) do
        if row.slug == "wood" then quantity = quantity + row.quantity end
    end
    local updated, err = pcall(Carry.SetCount, player, quantity)
    if not updated then warn("[game1][wood-carry] " .. tostring(err)) end
end

local function apply(changes, showCapacityNotice, existingTransfer, ownedExchange, receiptSource)
    if not remote then return false, "inventory_unavailable" end
    if next(changes) == nil then return false, "invalid_items" end
    for player in pairs(changes) do
        if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
            return false, "player_unavailable", player
        end
    end
    local ok, blocked, reason
    if ownedExchange then
        local player, plan = next(changes)
        local character = player.Character
        if not character or not character.Parent then return false, "character_unavailable" end
        -- Loot follows a validated kill even while an attack is active. Quest
        -- and purchase retain their existing alive/attack-lock requirements.
        if ownedExchange ~= "loot" and (character:GetAttribute("LifeState") ~= "Alive"
            or character:GetAttribute("AttackEndsAt") ~= nil) then return false, "character_unavailable" end
        if ownedExchange == "loot" then
            ok, blocked, reason = inventory.GrantLoot(player, plan.give)
        elseif ownedExchange == "quest" then
            ok, blocked, reason = inventory.QuestExchange(player,plan.take,plan.give)
        else
            local equipped = character:GetAttribute("EquippedItemInstanceId")
            ok, blocked, reason = inventory.Purchase(player, plan.take, plan.give, function(id)
                return id ~= equipped
            end)
        end
    else
        ok, blocked, reason = inventory.Apply(changes, existingTransfer)
    end
    if not ok then
        if showCapacityNotice and reason == "inventory_full" then
            remote:FireClient(blocked, {full = true})
        end
        return false, reason, blocked
    end
    local committedAt = Order.Next()
    for player, change in pairs(changes) do
        -- A net acquisition is not a request, a transfer intent, or an inventory snapshot.
        local acquired = {}
        for id, quantity in pairs(change.give) do
            local net = quantity - (change.take[id] or 0)
            if net > 0 then acquired[id] = net end
        end
        if next(acquired) ~= nil then committed:Fire(player, player.Character, table.freeze(acquired), committedAt) end
    end
    for player, change in pairs(changes) do
        -- A presentation failure cannot turn a committed grant into a retryable failure.
        local notified, failure = pcall(Service.Notify, player, change,
            ownedExchange or receiptSource)
        if not notified then warn("[game1][item-inventory] notify failed: " .. tostring(failure)) end
    end
    return true
end

-- Trusted server callers validate entitlement and consume their own event receipt.
function Service.Grant(player, items, showCapacityNotice, receiptSource)
    return apply({[player] = {take = {}, give = items}}, showCapacityNotice == true, nil, nil, receiptSource)
end

-- Catch quality is authored only by the authoritative server fishing roll.
function Service.GrantFish(player,id,quality)
    if not sessionOwned or player:GetAttribute("Game1GameplayTestActive")==true
        or not qualityAllowed(Catalog.Get(id),quality) then return false,"invalid_quality" end
    return apply({[player]={take={},give={[id]=1},qualities={[id]=quality}}},true,nil,nil,"fishing")
end

-- Trusted server-authored kill only. No client-supplied item plan.
-- Optional PG mode intentionally has no generic synchronous mutation contract.
function Service.GrantLoot(player, items)
    if StudioEconomyMode.Enabled then return false, "inventory_unavailable" end
    if player:GetAttribute("Game1GameplayTestActive") == true then return false, "inventory_unavailable" end
    return apply({[player] = {take = {}, give = items}}, true, false, "loot")
end

function Service.Take(player, items, receiptSource)
    return apply({[player] = {take = items, give = {}}}, nil, nil, nil, receiptSource)
end

function Service.Convert(player, cost, reward, receiptSource)
    return apply({[player] = {take = cost, give = reward}}, nil, nil, nil, receiptSource)
end

-- Trusted NPC multisell only. Ordinary grants/transfers never mint or move unique equipment.
function Service.Purchase(player, cost, reward)
    if not sessionOwned or player:GetAttribute("Game1GameplayTestActive") == true then return false, "unsupported_offer" end
    if type(cost) ~= "table" or next(cost) == nil or type(reward) ~= "table" or next(reward) == nil then
        return false, "invalid_offer"
    end
    for id in pairs(reward) do
        local item = type(id) == "number" and Catalog.Get(id)
        if not Kind.IsStack(item) and not Kind.IsUnique(item) then
            return false, "unsupported_offer"
        end
    end
    return apply({[player] = {take = cost, give = reward}}, false, false, "purchase")
end

-- Only a validated server quest action can call this; no client-supplied
-- inventory plans. The same receipt path reports one committed net batch.
function Service.QuestExchange(player, cost, reward)
    if not sessionOwned or player:GetAttribute("Game1GameplayTestActive") == true then return false, "quest_unavailable" end
    return apply({[player] = {take = cost, give = reward}}, false, false, "quest")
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
