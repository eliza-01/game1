-- Authoritative quest projections are read-only; buttons only send the NPC session token.
local replicated = game:GetService("ReplicatedStorage")
local shared = replicated:WaitForChild("Game1Shared")
local Items = require(shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Balance = require(shared:WaitForChild("balance"):WaitForChild("Balance"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local Ui = require(script.Parent:WaitForChild("ShopUi"))
local Card = {}
local function ru() return Language.Current() == "ru-ru" end
local function phrase(a, b) return if ru() then a else b end
local function itemName(id)
    local item = Items.Get(id)
    if not item then return "#" .. tostring(id) end
    return Text.Phrase("items." .. item.slug, item.name or item.slug)
end
local function instantTitle(title)
    if type(title) == "string" and title:find("%S") then return title end
    return phrase("Диалог с выдачей", "Reward dialogue")
end
local function targetName(id, kind)
    local monster = if kind == "kill" then Balance.Monster(id) else nil
    if monster then return phrase(monster.nameRu or monster.nameEn, monster.nameEn) or id end
    return Text.Phrase("actors." .. id, id)
end
function Card.Label(option)
    if option.type == "authored_quest_back" then return phrase("Назад", "Back") end
    if option.questIntent == "accept" then return phrase("Принять задание", "Accept quest") end
    if option.questIntent == "finish_talk" or (option.questIntent == "claim" and option.questHasExchange) then
        return phrase("Завершить квест", "Finish quest")
    end
    if option.questHasExchange and (option.questIntent == "claim_instant" or option.questIntent == "talk") then
        return phrase("Подтвердить", "Confirm")
    end
    if option.questIntent == "claim_instant" then return phrase("Забрать", "Take") end
    if option.questIntent == "claim" then return phrase("Получить награду", "Claim reward") end
    if option.questIntent == "talk" then return phrase("Поговорить", "Talk") end
    local suffix = if option.questStatus == "ready" then phrase(" · можно сдать", " · ready")
        elseif option.questStatus == "active" then phrase(" · в процессе", " · in progress")
        elseif option.questStatus == "completed" then phrase(" · завершено", " · completed") else ""
    local title = if option.questCompletionMode == "instant" then instantTitle(option.label) else option.label or ""
    return title .. suffix
end
function Card.Failure(reason)
    if reason == "insufficient_items" then return phrase("Не хватает нужных предметов.", "You don't have the required items.") end
    if reason == "inventory_full" then return phrase("В сумке нет места. Освободи ячейки и попробуй снова.", "Free some bag space and try again.") end
    if reason == "too_many_active" then return phrase("Слишком много активных заданий.", "Too many active quests.") end
    return phrase("Действие недоступно. Поговори с NPC ещё раз.", "Action unavailable. Talk to the NPC again.")
end
local function mountItemRows(items, name, order, parent)
    local labels = {}
    for i, itemRow in ipairs(items) do
        local row = Ui.frame(parent,name.."_"..i)
        row.LayoutOrder = order + i
        row.Size = UDim2.new(1,-5,0,0)
        row.AutomaticSize = Enum.AutomaticSize.Y
        local item = Items.Get(itemRow.itemId)
        Ui.itemIcon(row,if item then item.slug else "",28).Position = UDim2.fromOffset(0,1)
        local label = Ui.text(row,"",15,Ui.Accent,true)
        label.Name = "RewardName"
        label.Position = UDim2.fromOffset(37,0)
        label.Size = UDim2.new(1,-37,0,30)
        label.AutomaticSize = Enum.AutomaticSize.Y
        label.TextWrapped = true
        label.TextTruncate = Enum.TextTruncate.None
        labels[i] = label
    end
    return function()
        for i, label in ipairs(labels) do
            local itemRow = items[i]
            label.Text = itemName(itemRow.itemId) .. " ×" .. tostring(itemRow.count)
        end
    end
end

local function mountExchange(exchange, order, makeText, parent)
    local takeHeading,takeItems,giveHeading,giveItems
    if #exchange.take > 0 then
        takeHeading = makeText("QuestExchangeTake",16,order)
        takeItems = mountItemRows(exchange.take,"QuestExchangeTake",order,parent)
        order += #exchange.take + 1
    end
    if #exchange.give > 0 then
        giveHeading = makeText("QuestExchangeGive",16,order)
        giveItems = mountItemRows(exchange.give,"QuestExchangeGive",order,parent)
        order += #exchange.give + 1
    end
    return order,function()
        if takeHeading then takeHeading.Text = phrase("Ты отдаёшь","You give");takeItems() end
        if giveHeading then giveHeading.Text = phrase("Ты получаешь","You receive");giveItems() end
    end
end

local function mountInstant(quest, makeText, parent)
    local title = makeText("QuestTitle",20,2)
    title.Font = Enum.Font.GothamBold
    title.TextTruncate = Enum.TextTruncate.None
    local reply = makeText("QuestInstantReply",18,3)
    reply.TextTruncate = Enum.TextTruncate.None
    local status, heading, refresh
    if quest.status == "completed" then
        status = makeText("QuestPhase",15,4)
    elseif quest.exchange then
        local _, translate = mountExchange(quest.exchange,4,makeText,parent)
        refresh = translate
    elseif #quest.rewards > 0 then
        heading = makeText("QuestRewards",16,4)
        refresh = mountItemRows(quest.rewards,"QuestReward",4,parent)
    end
    return function()
        title.Text = instantTitle(quest.presentationTitle)
        reply.Text = quest.text or ""
        reply.Visible = reply.Text ~= ""
        if status then status.Text = phrase("Задание завершено", "Quest completed") end
        if heading then heading.Text = phrase("Награда", "Reward") end
        if refresh then refresh() end
    end
end

function Card.Mount(quest, makeText, parent)
    if quest.completionMode == "instant" then return mountInstant(quest,makeText,parent) end
    local heading = makeText("QuestTitle", 20, 2)
    local phase = makeText("QuestPhase", 15, 3)
    local description = makeText("QuestDescription", 15, 4)
    local start, startLabels = nil, {}
    local order = 5
    local refreshExchange
    if quest.exchange then order,refreshExchange = mountExchange(quest.exchange,order,makeText,parent) end
    local focus = quest.action == "finish_talk" or (quest.action == "talk" and quest.exchange ~= nil)
    for i in ipairs(if quest.exchange then {} else quest.startItems or {}) do
        if start == nil then start = makeText("QuestStartingItems",16,order);order += 1 end
        startLabels[i] = makeText("QuestStartItem_"..i,14,order)
        order += 1
    end
    local objectives = makeText("QuestObjectives",16,order)
    local objectiveLabels = {}
    local shownObjectives = if focus then {} else quest.objectives
    for i, step in ipairs(shownObjectives) do
        objectiveLabels[i] = makeText("QuestObjective_"..i,if step.active then 16 else 14,order+i)
    end
    order += #shownObjectives + 1
    local rewardHeading = makeText("QuestRewards",16,order)
    local rewards = {}
    local shownRewards = if quest.exchange and quest.action ~= "accept" then {} else quest.rewards
    for i in ipairs(shownRewards) do rewards[i] = makeText("QuestReward_"..i,14,order+i) end
    return function()
        heading.Text = quest.title
        description.Text, description.Visible = quest.description, not focus and quest.description ~= ""
        if refreshExchange then refreshExchange() end
        local currentIndex
        for i, step in ipairs(quest.objectives) do if step.active then currentIndex = i; break end end
        local ender = quest.turnInNpc or {}
        local enderName = Text.Name(ender.nameKey,ender.actorKey,ender.fallback)
        phase.Text = if quest.status == "completed" then phrase("Задание завершено", "Quest completed")
            elseif quest.status == "ready" then (
                if quest.action == "claim" then phrase("Можно получить награду", "Ready to claim")
                else phrase("Сдай задание: ", "Turn in to: ") .. enderName)
            elseif currentIndex then phrase("Текущая цель: ", "Current objective: ") .. currentIndex .. "/" .. #quest.objectives
            else ""
        phase.Visible = not focus and phase.Text ~= ""
        if start then
            start.Text = phrase("Выдаётся при принятии", "Given on acceptance")
            for i, row in ipairs(quest.startItems) do
                startLabels[i].Text = itemName(row.itemId) .. " ×" .. tostring(row.count)
            end
        end
        objectives.Text = phrase("Цели", "Objectives")
        objectives.Visible = #shownObjectives > 0
        for i, step in ipairs(shownObjectives) do
            local action = if step.type == "kill" then phrase("Убить", "Kill")
                elseif step.type == "obtain" then phrase("Получить", "Obtain") else phrase("Поговорить", "Talk to")
            local name = if step.items then ""
                elseif step.itemId then itemName(step.itemId)
                elseif step.npc then Text.Name(step.npc.nameKey,step.npc.actorKey,step.npc.fallback)
                else targetName(step.targetId,step.type)
            if step.items then
                -- One wrapped, scrolling label per stage, not a row of tiny mobile inputs.
                local lines = {string.format("%d. %s:",i,action)}
                for _, row in ipairs(step.items) do
                    table.insert(lines,string.format("  %s (%d/%d)",itemName(row.itemId),row.current,row.count))
                end
                objectiveLabels[i].Text = table.concat(lines,"\n")
            else
                objectiveLabels[i].Text = string.format("%d. %s: %s (%d/%d)",i,action,name,step.current,step.count)
            end
        end
        rewardHeading.Text = phrase("Награда", "Reward")
        local showReward = #shownRewards > 0 and not focus
        rewardHeading.Visible = showReward
        for i, row in ipairs(shownRewards) do
            rewards[i].Text = itemName(row.itemId) .. " ×" .. tostring(row.count)
            rewards[i].Visible = showReward
        end
    end
end
return table.freeze(Card)
