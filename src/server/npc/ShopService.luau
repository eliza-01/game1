-- Authoritative Multisell: charged and delivered by the active inventory owner.
local Players = game:GetService("Players")
local Http = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local Items = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))
local catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local Interaction = require(script.Parent:WaitForChild("NpcInteractionService"))
local Capabilities = require(script.Parent:WaitForChild("NpcCapabilityRegistry"))
local Offers = require(script.Parent:WaitForChild("ShopOfferBook"))
local Tutorial = require(script.Parent:WaitForChild("PurchaseQuestTutorial"))
local inventory = script.Parent.Parent:WaitForChild("inventory")
local Mode = require(inventory:WaitForChild("StudioEconomyMode"))
local Rewards = require(inventory:WaitForChild("RewardReceipts"))
local SessionInventory = if not Mode.Enabled then require(inventory:WaitForChild("ItemInventoryService")) else nil
local Durable = if Mode.Enabled and not Mode.Isolated then require(inventory:WaitForChild("StudioEconomyHttp")) else nil
local Service = {}
local shops = catalog.shops or {}
local sessions, cached = {}, {}
local SESSION = table.freeze({writable = true, currency = Mode.SessionGoldItemId ~= nil, uniqueDebit = true, uniqueCredit = true})
local STACK = table.freeze({writable = true})
-- Existing durable bridge accepts stack debits + equipment credit. It cannot yet fence equipped instances.
local DURABLE = table.freeze({writable = true, uniqueCredit = true})
local READ_ONLY = table.freeze({writable = false})
local backend = if Mode.Isolated then READ_ONLY elseif Durable then DURABLE
    elseif Mode.SessionOwned then SESSION else STACK
local remote

local function resolve(shopId)
    local shop = type(shopId) == "string" and shops[shopId]
    if type(shop) == "table" and type(shop.title) == "string" and shop.title:find("%S") then return shop end
end

local function bound(npc, shopId)
    local roleId = npc:GetAttribute("NpcRoleId")
    local role = roleId and catalog.roles[roleId]
    local dialog = role and catalog.dialogs[role.dialog]
    for _, action in ipairs(dialog and (dialog.actions or role.actions) or {}) do
        if action.type == "open_shop" and action.shopId == shopId then return true end
    end
    return false
end

function Service.GetTitle(shopId)
    local shop = resolve(shopId)
    return if shop then shop.title else nil
end

local function permitted(player, session)
    if player.Character ~= session.character or os.clock() > session.expires then return false end
    return bound(session.npc, session.shopId) and Interaction.IsAllowed(player, session.npc)
end

local function offerBook(shopId, shop)
    local book = cached[shopId]
    if not book then
        local pages, offers = Offers.Build(shop, Items, backend)
        book = {pages = pages, offers = offers}
        cached[shopId] = book
    end
    return book
end

function Service.Open(player, shopId, npc)
    local shop = resolve(shopId)
    if not remote or not shop or not bound(npc, shopId) or not Interaction.IsAllowed(player, npc) then return end
    local current = sessions[player]
    if current and current.busy then return end
    if player:GetAttribute("Game1GameplayTestActive") == true then return end
    local book = offerBook(shopId, shop)
    if not current or current.shopId ~= shopId or current.npc ~= npc or not permitted(player, current) then
        current = {token = Http:GenerateGUID(false), seq = 1, npc = npc, shopId = shopId,
            character = player.Character, book = book, expires = os.clock() + 180}
        sessions[player] = current
    end
    Interaction.OpenWindow(player, npc, "blacksmith", {
        shopId = shopId, revision = catalog.revision, npcName = npc:GetAttribute("NpcDisplayName"),
        title = shop.title, pages = book.pages, session = current.token, nextSeq = current.seq,
        questGuide = Tutorial.Open(player,current.character,npc,shopId,book.pages),
    })
end

local function execute(player, session, offer, operation)
    if player:GetAttribute("Game1GameplayTestActive") == true then return false, "shop_expired", false end
    if Durable then
        local owner = Mode.Owner(session.character)
        if not owner then return false, "persistent_profile_required", false end
        local result, reason = Durable.NpcPurchase(owner, operation, offer.take, offer.give)
        if not result then
            return false, reason, reason == "economy_unavailable"
        end
        return result.ok == true, result.error, false
    end
    if SessionInventory then
        local transact = if Mode.SessionOwned then SessionInventory.Purchase else SessionInventory.Convert
        local ok, reason = transact(player, offer.take, offer.give)
        return ok, reason, false
    end
    return false, "ownership_read_only", false
end

local function purchase(player, token, key, seq)
    local s = sessions[player]
    if not s or type(token) ~= "string" or token ~= s.token or not permitted(player, s) then
        return {ok = false, error = "shop_expired"}
    end
    if type(key) ~= "string" or #key > 30 or type(seq) ~= "number" then
        return {ok = false, error = "invalid_offer"}
    end
    if s.last and s.last.seq == seq and s.last.key == key then return s.last.result end
    if s.seq ~= seq then return {ok = false, error = "shop_stale", nextSeq = s.seq} end
    local offer = s.book.offers[key]
    if not offer or offer.error then return {ok = false, error = if offer then offer.error else "invalid_offer"} end
    if s.busy then return {ok = false, error = "economy_busy"} end
    if s.pending and s.pending.key ~= key then return {ok = false, error = "retry_same_offer"} end
    local now = os.clock()
    if now - (s.lastAttempt or -math.huge) < .35 then return {ok = false, error = "economy_busy"} end
    s.lastAttempt = now
    s.pending = s.pending or {key = key, operation = if Durable then Http:GenerateGUID(false) else nil}
    s.busy = true
    local ran, ok, reason, uncertain = pcall(execute, player, s, offer, s.pending.operation)
    s.busy = false
    if uncertain or not ran and Durable then
        return {ok = false, error = "economy_unavailable"}
    end
    if not ran then ok, reason = false, "inventory_refresh_required" end
    s.pending = nil
    s.seq += 1
    s.expires = os.clock() + 180
    local result = {ok = ok, error = reason, nextSeq = s.seq}
    s.last = {seq = seq, key = key, result = result}
    -- Session inventory already reported its net gain. Only the durable path
    -- needs an explicit receipt here, once the replay record is set.
    if ok and Durable then
        Rewards.Items(player, Rewards.Deltas(offer.take, offer.give), s.character)
    end
    return result
end

function Service.Start()
    if remote then return end
    remote = Instance.new("RemoteFunction")
    remote.Name = "NpcShopPurchase"
    remote.OnServerInvoke = purchase
    remote.Parent = RS:WaitForChild("Game1Remotes")
    Players.PlayerRemoving:Connect(function(player) sessions[player] = nil end)
    Capabilities.Register("open_shop", function(player, npc, action)
        Service.Open(player, action.shopId, npc)
    end)
end
return table.freeze(Service)
