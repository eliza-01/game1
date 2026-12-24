--!strict
-- Server-only XP/gold progression. Existing profile owns persistence; no reward remotes.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Profiles = require(script.Parent:WaitForChild("CharacterCreationProfileStore"))
local View = require(script.Parent:WaitForChild("CharacterProgressionView"))
local Loadout = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestLoadout"))
local DamageSignals = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("ActorDamageSignals"))
local MonsterLoot = require(script.Parent.Parent:WaitForChild("monster"):WaitForChild("MonsterLoot"))
local inventory = script.Parent.Parent:WaitForChild("inventory")
local Rewards = require(inventory:WaitForChild("RewardReceipts"))
local Mode = require(inventory:WaitForChild("StudioEconomyMode"))
local itemGoldId = Mode.SessionGoldItemId
local Items = require(inventory:WaitForChild("ItemInventoryService"))
local Service = {}
local GameOptions = require(Shared:WaitForChild("GameOptions"))
local profileIds: {[Model]: string} = setmetatable({}, {__mode = "k"}) :: any
local sessionGoldReceipts: {[Player]: {[string]: boolean}} = setmetatable({}, {__mode = "k"}) :: any
local rewardedKills: {[Model]: boolean} = setmetatable({}, {__mode = "k"}) :: any
local SESSION_OWNER = "@session"
local started = false
local function values(player: Player): (number, number, boolean)
    local record = Profiles.Get(player)
    if record then
        if Mode.RosterOwned and itemGoldId and Items.HasGameplayProfile(player) then
            return Balance.NormalizeXP(record.xp), Items.Count(player,itemGoldId), true
        end
        return Balance.NormalizeXP(record.xp), Balance.NormalizeGold(record.gold), false
    end
    local xp = Balance.NormalizeXP(player:GetAttribute("CharacterXP"))
    if Items and itemGoldId then return xp, Items.Count(player, itemGoldId), true end
    return xp, Balance.NormalizeGold(player:GetAttribute("CharacterGold")), false
end
local function publish(player: Player, character: Model?, xp: number, gold: number, earned: boolean?, goldFromItems: boolean?)
    local level = Balance.LevelForXP(xp)
    player:SetAttribute("CharacterXP", xp)
    player:SetAttribute("CharacterGold", if goldFromItems then nil else gold)
    player:SetAttribute("CharacterLevel", level)
    if character then View.Publish(character, xp, gold, earned, goldFromItems) end
end
function Service.LevelForPlayer(player: Player): number
    local xp = values(player)
    return Balance.LevelForXP(xp)
end
function Service.Attach(player: Player, character: Model)
    if Loadout.Get(player) then return end -- GP owns the transient projection
    local record = Profiles.Get(player)
    if record then profileIds[character] = record.id end
    local xp, gold, goldFromItems = values(player)
    character:SetAttribute("Game1SessionGoldMirror", if goldFromItems then true else nil)
    publish(player, character, xp, gold, false, goldFromItems)
end
function Service.QuestProfile(player: Player, character: Model): string?
    if player.Parent ~= Players or player.Character ~= character or Loadout.Get(player)
        or character:GetAttribute("Game1GameplayTestOwner") ~= nil then return nil end
    local record = Profiles.Get(player)
    local id = profileIds[character]
    if record then return if id == record.id then id else nil end
    -- With creation disabled, both the legacy fallback and the bag belong to this session.
    return if id == nil and GameOptions.CharacterCreationSettings().enabled ~= true then SESSION_OWNER else nil
end

function Service.AwardQuestGold(player: Player, character: Model, profileId: string, questId: string, amount: number): (boolean, string?)
    if Service.QuestProfile(player, character) ~= profileId then return false, "persistent_profile_required" end
    if type(questId) ~= "string" or type(amount) ~= "number"
        or #questId > 64 or not questId:match("^[a-z0-9][a-z0-9_]*$")
        or amount < 1 or amount > 1000000 or amount % 1 ~= 0 then return false, "quest_gold_invalid" end
    local gained: number?, reason: string?
    if profileId == SESSION_OWNER then
        local receipts = sessionGoldReceipts[player]
        local received = receipts and receipts[questId]
        if received == true then return true end
        if received == false then return false, "economy_busy" end
        if Items and itemGoldId then
            receipts = receipts or {}
            receipts[questId] = false -- reserve the local receipt before post-commit presentation
            sessionGoldReceipts[player] = receipts
            local ran, ok, reason = pcall(Items.Grant, player, {[itemGoldId] = amount}, false, "quest")
            if not ran or not ok then
                receipts[questId] = nil
                return false, if ran and reason == "inventory_full" then "quest_gold_unavailable" else "economy_unavailable"
            end
            receipts[questId] = true
            return true -- inventory published the new HUD balance and the item receipt
        end
        local _, gold = values(player)
        local total = gold + amount
        if Balance.NormalizeGold(total) ~= total then return false, "quest_gold_capacity" end
        -- Both the canonical attribute and the receipt belong to this player session; no yield.
        player:SetAttribute("CharacterGold", total)
        receipts = receipts or {}
        receipts[questId] = true
        sessionGoldReceipts[player] = receipts
        gained = amount
    elseif Mode.RosterOwned and itemGoldId then
        local record=Profiles.Get(player)
        if not record or record.id~=profileId or not Items.HasGameplayProfile(player) then return false,"persistent_profile_required" end
        local receipts=record.questGoldReceipts or {}
        record.questGoldReceipts=receipts
        if receipts[questId] then return true end
        local ok, failure=Items.Grant(player,{[itemGoldId]=amount},false,"quest")
        if not ok then return false,failure end
        receipts[questId]=amount
        return true
    else
        gained, reason = Profiles.GrantQuestGold(player, profileId, questId, amount)
        if gained == nil then return false, reason end
    end
    if gained > 0 and Service.QuestProfile(player, character) == profileId then
        local xp, gold = values(player)
        local ok, err = pcall(function()
            publish(player, character, xp, gold)
            Rewards.Gold(character, gained, "quest")
        end)
        if not ok then warn("[game1][quest-reward] " .. tostring(err)) end
    end
    return true
end

function Service.Start()
    if started then return end
    started = true
    DamageSignals.Event:Connect(function(attacker: Model?, target: Model, _attempted: number, applied: number, killed: boolean)
        if not killed or applied <= 0 or not attacker or target:GetAttribute("Game1MonsterRuntime") ~= true then return end
        local player = Players:GetPlayerFromCharacter(attacker)
        if not player or player.Character ~= attacker then return end
        if rewardedKills[target] then return end
        rewardedKills[target] = true
        if attacker:GetAttribute("Game1GameplayTestOwner") or target:GetAttribute("Game1GameplayTestOwner") then
            Loadout.Reward(player, attacker, target)
            return
        end
        local xp, gold, goldFromItems = values(player)
        xp = Balance.NormalizeXP(xp + Balance.NormalizeXP(target:GetAttribute("RewardXP")))
        local profileId = tostring(target:GetAttribute("MonsterBalanceId") or "")
        local ran, awards, reason = pcall(MonsterLoot.Roll, profileId)
        if not ran or not awards then
            warn("[game1][monster-loot] " .. tostring(if ran then reason else awards))
            awards = {}
        end
        if goldFromItems and itemGoldId then
            -- All rolled items, including gold, use one staged inventory grant.
            local record=Profiles.Get(player)
            if record then record.xp=xp end
            publish(player, attacker, xp, gold, true, true)
        else
            -- Roster/legacy wallet authority must consume the SAME rolled gold
            -- rather than mint it into a second inventory or roll it again.
            gold = Balance.NormalizeGold(gold + (awards[61] or 0))
            awards[61] = nil
            local record = Profiles.Get(player)
            if record then record.xp = xp; record.gold = gold end
            publish(player, attacker, xp, gold, true)
        end
        if next(awards) ~= nil then
            local grantRan, ok, grantReason = pcall(Items.GrantLoot, player, awards)
            if not grantRan or not ok then
                warn("[game1][monster-loot] " .. tostring(if grantRan then grantReason else ok))
            end
        end
    end)
end
return table.freeze(Service)
