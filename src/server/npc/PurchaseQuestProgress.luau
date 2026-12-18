-- Staged tutorial awards. Quest/tool identifiers persist beside their items.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Items = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))
local catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local Plan = require(script.Parent:WaitForChild("PurchaseQuestPlan"))
local Interaction = require(script.Parent:WaitForChild("NpcInteractionService"))
local inventory = script.Parent.Parent:WaitForChild("inventory")
local Mode = require(inventory:WaitForChild("StudioEconomyMode"))
local Session = if not Mode.Enabled then require(inventory:WaitForChild("ItemInventoryService")) else nil
local Durable = if Mode.Enabled and not Mode.Isolated then require(inventory:WaitForChild("StudioEconomyHttp")) else nil
local Rewards = require(inventory:WaitForChild("RewardReceipts"))
local Progress = {}
local stages, busy, lastCompletion = {}, {}, {}
local indexed, started = {}, false

local function current(player, character)
    return player.Parent == Players and character ~= nil and player.Character == character
        and character:GetAttribute("Game1GameplayTestOwner") == nil
        and player:GetAttribute("Game1GameplayTestActive") ~= true
end

function Progress.Configured(questId)
    local quest = catalog.quests and catalog.quests[questId]
    return quest ~= nil and type(quest.purchase) == "table"
end

local function planFor(questId)
    local plan = indexed[questId]
    if plan then return plan end
    plan = Plan.Resolve(catalog, Items, questId, Mode.SessionGoldItemId)
    local quest = catalog.quests and catalog.quests[questId]
    if plan and quest and #plan.packages == #quest.purchase.toolSlugs then indexed[questId] = plan end
    return plan
end

-- Read-only preview uses the same canonical plan and cache as the grant.
function Progress.TutorialPlan(questId)
    return if Progress.Configured(questId) then planFor(questId) else nil
end

function Progress.CanOffer(questId)
    if not Progress.Configured(questId) then return false end
    local plan = planFor(questId)
    return plan ~= nil and #plan.packages > 0
end

local function claim(player, character, owner, state, plan, package, profileId)
    if Durable then
        local outcome, reason = Durable.PurchaseQuest(owner, package.key, plan.shopId, plan.targetNpcId, package.materials)
        if not outcome or outcome.ok ~= true then return "failed", outcome and outcome.error or reason end
        if outcome.granted == true and current(player, character) then
            local notified, why = pcall(Rewards.Items, player, Rewards.Deltas({}, package.materials), character)
            if not notified then warn("[game1][quest-reward] " .. tostring(why)) end
        end
        return outcome.stage, nil, owner.characterId == profileId
    end
    local stage = state[package.key]
    if stage then return stage.step, nil, stage.profileId == profileId end
    local ok, reason = Session.Grant(player, package.materials)
    if not ok then return "failed", reason end
    -- The material inventory is player-session-owned, not roster-owned.
    -- Only the roster that received the material package may use it as Gold eligibility.
    state[package.key] = {step = "accepted", profileId = profileId, materials = package.materials}
    return "accepted", nil, true
end

local function claimBudget(player, character, owner, state, plan, questId, profileId)
    local budget = plan.budget
    if Durable then
        local outcome, reason = Durable.PurchaseQuestBudget(owner, questId, plan.shopId, plan.targetNpcId,
            budget.materials, budget.history)
        if not outcome then return "failed", reason end
        if not outcome.ok then return "failed", outcome.error, outcome.confirmed == true and owner.characterId == profileId end
        if current(player, character) and type(outcome.deltas) == "table" and #outcome.deltas > 0 then
            local notified, why = pcall(Rewards.Items, player, outcome.deltas, character)
            if not notified then warn("[game1][quest-reward] " .. tostring(why)) end
        end
        return outcome.stage, nil, owner.characterId == profileId
    end
    local totals, delta, complete, accepted, eligible = {}, {}, false, false, false
    local function include(stage)
        if not stage then return end
        accepted = accepted or stage.step == "accepted"
        complete = complete or stage.step == "complete"
        eligible = eligible or stage.profileId == profileId
        for id, quantity in pairs(stage.materials or {}) do totals[id] = (totals[id] or 0) + quantity end
    end
    local stage = state[budget.key]
    include(stage)
    for _, key in ipairs(budget.history) do include(state[key]) end
    for id, quantity in pairs(budget.materials) do
        if quantity > (totals[id] or 0) then delta[id] = quantity - (totals[id] or 0) end
    end
    if next(delta) == nil then return if accepted then "accepted" elseif complete then "complete" else "failed", nil, eligible end
    local ok, reason = Session.Grant(player, delta)
    if not ok then return "failed", reason, eligible end
    local issued = table.clone(stage and stage.materials or {})
    for id, quantity in pairs(delta) do issued[id] = (issued[id] or 0) + quantity end
    state[budget.key] = {step = "accepted", profileId = (stage and stage.profileId) or profileId, materials = issued}
    return "accepted", nil, (not stage or stage.profileId == profileId) or eligible
end

function Progress.Accept(player, character, definitionId, questId)
    if not Progress.Configured(questId) then return "navigation" end
    if not current(player, character) then return "failed", "character_unavailable" end
    local roleId = catalog.assignments[definitionId]
    local role = roleId and catalog.roles[roleId]
    local dialog = role and catalog.dialogs[role.dialog]
    if not dialog or dialog.quest ~= questId then return "failed", "character_unavailable" end
    if busy[player] then return "failed", "economy_busy" end
    local plan = planFor(questId)
    if not plan or #plan.packages == 0 then return "navigation" end
    if not Durable and not Session then return "failed", "ownership_read_only" end
    local owner = Durable and Mode.Owner(character)
    if Durable and not owner then return "failed", "persistent_profile_required" end
    local progression = if plan.rewardGold
        then require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterProgressionService")) else nil
    local profileId = if progression then progression.QuestProfile(player, character) else nil
    if owner and owner.characterId ~= profileId then profileId = nil end

    local state = stages[player] or {}
    if Session then stages[player] = state end
    busy[player] = true
    local accepted, complete, failure, goldEligible = false, false, nil, false
    for _, package in ipairs(if plan.budget then {plan.budget} else plan.packages) do
        if not current(player, character) then break end
        local ran, status, reason, eligible
        if plan.budget then
            ran, status, reason, eligible = pcall(claimBudget, player, character, owner, state, plan, questId, profileId)
        else
            ran, status, reason, eligible = pcall(claim, player, character, owner, state, plan, package, profileId)
        end
        goldEligible = goldEligible or (ran and eligible == true)
        if ran and (status == "accepted" or status == "complete") then
            accepted = accepted or status == "accepted"
            complete = complete or status == "complete"
        else
            if not ran then warn("[game1][purchase-quest] " .. tostring(status)) end
            failure = if ran then reason or "economy_unavailable" else "economy_unavailable"
        end
    end
    local goldFailure
    -- A confirmed accepted or completed package can retry its independent roster receipt.
    if progression and profileId and goldEligible and current(player, character) then
        local ran, ok, reason = pcall(progression.AwardQuestGold, player, character, profileId, questId, plan.rewardGold)
        if not ran then warn("[game1][quest-reward] " .. tostring(ok)) end
        if not ran or not ok then goldFailure = (if ran then reason else nil) or "quest_gold_unavailable" end
    end
    busy[player] = nil
    if not current(player, character) then return "failed", "character_unavailable" end
    if goldFailure then return "failed", goldFailure end
    if accepted then lastCompletion[player] = nil; return "accepted" end
    if failure then return "failed", failure end
    return if complete then "complete" else "navigation"
end

local function opened(player, character, npc, kind, payload)
    if kind ~= "blacksmith" or not current(player, character) or busy[player] then return end
    local shopId, definitionId = payload.shopId, npc:GetAttribute("NpcDefinitionId")
    if type(definitionId) ~= "string" or not Plan.Binds(catalog, definitionId, shopId) then return end
    local now = os.clock()
    if Durable and now - (lastCompletion[player] or -math.huge) < .75 then return end
    local owner = Durable and Mode.Owner(character)
    if Durable and not owner then return end
    for questId, quest in pairs(catalog.quests or {}) do
        if quest.targetNpcId ~= definitionId or not Progress.Configured(questId) or quest.purchase.shopId ~= shopId then continue end
        local keys = Plan.Keys(questId, quest) or {}
        local budgetKey = if quest.purchase.materialBudget ~= nil then Plan.BudgetKey(questId) else nil
        if budgetKey then table.insert(keys, {key = budgetKey}) end
        for _, entry in ipairs(keys) do
            if not current(player, character) then return end
            if Durable then
                busy[player], lastCompletion[player] = true, now
                local ok, issue = pcall(Durable.PurchaseQuest, owner, entry.key, shopId, definitionId)
                busy[player] = nil
                if not ok then warn("[game1][purchase-quest] closeout request failed: " .. tostring(issue)) end
            elseif Session then
                local state = stages[player]
                local stage = state and state[entry.key]
                if stage and stage.step == "accepted" then stage.step = "complete" end
            end
        end
    end
end

function Progress.Start()
    if started then return end
    started = true
    Interaction.AfterWindowOpened(opened)
    Players.PlayerRemoving:Connect(function(player)
        stages[player], busy[player], lastCompletion[player] = nil, nil, nil
    end)
end

return table.freeze(Progress)
