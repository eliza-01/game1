--!strict
-- NPC buffer: authored offers and trusted inventory, never client-supplied prices.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local BufferEffects = require(script.Parent:WaitForChild("BufferEffects"))
local Inventory = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("ItemInventoryService"))
local Economy = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("StudioEconomyMode"))
local Interaction = require(script.Parent:WaitForChild("NpcInteractionService"))
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local Service = {}
local sessions, busy = {}, {}
local opened, purchase
local GOLD = 61
local function profile(npc, id)
    if not npc or not npc:IsA("Model") or type(id) ~= "string" then return nil end
    local roleId = npc:GetAttribute("NpcRoleId")
    local role = type(roleId) == "string" and Catalog.roles[roleId]
    local row = Catalog.buffers and Catalog.buffers[id]
    if type(role) ~= "table" or role.bufferId ~= id or type(row) ~= "table" then return nil end
    return row
end
local function valid(player, session)
    return player.Parent == Players and player.Character == session.character
        and player:GetAttribute("Game1GameplayTestActive") ~= true
        and player:GetAttribute("CharacterCreationPending") ~= true
        and session.character and session.character.Parent
        and session.character:GetAttribute("LifeState") == "Alive"
        and profile(session.npc, session.id) ~= nil
        and Interaction.IsAllowed(player, session.npc)
end
function Service.Open(player, npc, id)
    local row = profile(npc, id)
    if not opened or not row or not Interaction.IsAllowed(player, npc) or not player.Character
        or player:GetAttribute("Game1GameplayTestActive") == true
        or player:GetAttribute("CharacterCreationPending") == true then return false end
    local offers = {}
    for _, offer in ipairs(row.offers or {}) do
        if type(offer) == "table" and BufferEffects.Resolve(offer.effect,player.Character)
            and type(offer.price) == "number" and offer.price >= 0
            and offer.price <= 1000000000 and offer.price % 1 == 0 then
            table.insert(offers, {effect=offer.effect, price=offer.price})
        end
    end
    sessions[player] = {character=player.Character,npc=npc,id=id}
    opened:FireClient(player, npc, tostring(row.title or "Buffer"), offers)
    return true
end
local function buy(player, effect, skillId)
    local session = sessions[player]
    if not session or not valid(player, session) then return {ok=false,message="Move closer to the buffer"} end
    local character = session.character
    if not BufferEffects.CanReceive(character) then
        return {ok=false,message="Cannot receive buffs now"}
    end
    local definition = BufferEffects.Resolve(effect,character)
    if not definition or definition.id~=skillId then return {ok=false,message="Buff grade unavailable for your level"} end
    local row = profile(session.npc, session.id)
    local price
    for _, offer in ipairs(row.offers or {}) do
        if offer.effect == effect and type(offer.price) == "number" and offer.price >= 0
            and offer.price <= 1000000000 and offer.price % 1 == 0 then price = offer.price; break end
    end
    if not definition or price == nil then return {ok=false,message="Unknown buff"} end
    -- Paid offers fail closed when no transactional gold authority is available.
    if price > 0 then
        if Economy.SessionGoldItemId ~= GOLD or not Inventory.IsTransactionalAvailable() then
            return {ok=false,message="Inventory unavailable"}
        end
        if Inventory.Count(player, GOLD) < price then return {ok=false,message="Not enough gold"} end
        local paid = Inventory.Take(player, {[GOLD]=price}, "buffer")
        if not paid then return {ok=false,message="Payment failed"} end
    end
    local applied, success = pcall(BufferEffects.Apply, character, definition)
    if not applied or not success then
        if price > 0 then
            local refunded = Inventory.Grant(player, {[GOLD]=price}, false, "buffer_refund")
            if not refunded then warn("[game1][buffer] gold refund failed for "..player.UserId) end
        end
        return {ok=false,message="Buff not applied"}
    end
    return {ok=true,message="Buff received"}
end
function Service.Start()
    if opened then return end
    local remotes = RS:WaitForChild("Game1Remotes")
    opened = Instance.new("RemoteEvent"); opened.Name = "NpcBufferOpen"; opened.Parent = remotes
    purchase = Instance.new("RemoteFunction"); purchase.Name = "NpcBufferPurchase"; purchase.Parent = remotes
    purchase.OnServerInvoke = function(player, effect, skillId)
        if busy[player] then return {ok=false,message="Please wait"} end
        busy[player]=true
        local ok, response = pcall(buy, player, effect, skillId)
        busy[player]=nil
        if not ok then warn("[game1][buffer] "..tostring(response)); return {ok=false,message="Purchase failed"} end
        return response
    end
    Players.PlayerRemoving:Connect(function(player) sessions[player]=nil; busy[player]=nil end)
end
return table.freeze(Service)