-- Presentation-only projection and one-shot handoff. Quest/stock mutations belong
-- to their existing authorities; UI state cannot advance either one.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Items = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))
local Mode = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("StudioEconomyMode"))
local Progress = require(script.Parent:WaitForChild("PurchaseQuestProgress"))
local Tutorial = {}
local participants = {}
local get = Progress.TutorialPlan
local function stateFor(player, character)
    local state = participants[player]
    return if state and state.character==character then state else nil
end
Players.PlayerRemoving:Connect(function(player) participants[player]=nil end)

function Tutorial.Rewards(player, character, questId)
    if Mode.Isolated then return nil end
    local plan = get(questId)
    if not plan or #plan.packages==0 then return nil end
    local state = stateFor(player,character)
    if state and state.done[questId] then return nil end
    local totals = {}
    if plan.budget then
        totals = plan.budget.materials
    else
        for _, package in ipairs(plan.packages) do
            for id, quantity in pairs(package.materials) do totals[id]=(totals[id] or 0)+quantity end
        end
    end
    local rewards = {}
    for id, quantity in pairs(totals) do
        local item = Items.Get(id)
        if item then table.insert(rewards,{slug=item.slug,quantity=quantity}) end
    end
    table.sort(rewards,function(a,b) return a.slug<b.slug end)
    if plan.rewardGold then table.insert(rewards,{slug="gold",quantity=plan.rewardGold}) end
    return rewards
end

function Tutorial.NoteResult(player, character, questId, status)
    if not character or player.Character~=character or (status~="accepted" and status~="complete") then return end
    local plan = get(questId)
    if not plan then return end
    local state = stateFor(player,character)
    if not state then
        state={character=character,done={},seen={}}
        participants[player]=state
    end
    state.done[questId]=true
    if status=="accepted" and not state.seen[questId] then state.armed=questId end
end

function Tutorial.Open(player, character, npc, shopId, pages)
    local state = stateFor(player,character)
    local questId = state and state.armed
    if not questId then return nil end
    local plan = get(questId)
    if not plan or plan.shopId~=shopId or npc:GetAttribute("NpcDefinitionId")~=plan.targetNpcId then return nil end
    local goals, offers = {}, {}
    for _, entry in ipairs(plan.packages) do goals[entry.slug]=true end
    for _, page in ipairs(pages) do
        for _, recipe in ipairs(page.recipes or {}) do
            local product = recipe.product
            if product and goals[product.slug] and not recipe.unavailable and type(recipe.offerKey)=="string" then
                offers[recipe.offerKey]=product.slug
            end
        end
    end
    -- Completion of the quest after ShopOpen no longer controls this window.
    state.armed=nil
    state.seen[questId]=true
    return if next(offers) then offers else nil
end

return table.freeze(Tutorial)
