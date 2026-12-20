-- Authoritative quest projections are read-only; buttons only send the NPC session token.
local replicated = game:GetService("ReplicatedStorage")
local shared = replicated:WaitForChild("Game1Shared")
local Items = require(shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local Ui = require(script.Parent:WaitForChild("ShopUi"))
local Copy = require(script.Parent:WaitForChild("QuestJournalCopy"))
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
function Card.Label(option)
    if option.type == "authored_quest_back" then return phrase("Назад", "Back") end
    if option.questIntent == "accept" then return phrase("Принять задание", "Accept quest") end
    if option.questIntent == "finish_talk" and option.questHasExchange then
        return phrase("Обменять и завершить", "Exchange and finish")
    end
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

local function hasRows(rows)
    return type(rows)=="table" and #rows>0
end

local function payouts(quest,accepted)
    if quest.status=="completed" then return nil,nil,nil end
    local action=if accepted then nil else quest.action
    local final=quest.finalRewards or quest.rewards
    if not action then return final,nil,nil end
    local exchange=quest.exchange
    local last=quest.actionPayoutIsFinal==true or action=="finish_talk" or action=="claim" or action=="claim_instant"
    local present=quest.actionPayout
    if present==nil then
        -- Compatible with old, already-synced snapshots; never infer a grant without a live action.
        if exchange then present=exchange.give
        elseif action=="accept" then present=quest.startItems
        elseif last then present=final end
    end
    if last and hasRows(present) then final=nil end
    return final,exchange and exchange.take,present
end

local function goalText(quest,accepted)
    if quest.completionMode=="instant" or quest.status=="completed" then return "" end
    local action=if accepted then nil else quest.action
    local exchange=quest.exchange
    if (action=="talk" or action=="finish_talk") and exchange then
        local takes,gives=hasRows(exchange.take),hasRows(exchange.give)
        if takes and gives then return Copy.Get("exchangeItems") end
        if takes then return Copy.Get("handOverItems") end
        if gives then return Copy.Get("takeItems") end
    end
    if quest.status=="ready" then
        if action=="claim" then
            if hasRows(exchange and exchange.take) then return Copy.Get("handOverItems") end
            return Copy.Get(if hasRows(quest.actionPayout or quest.finalRewards or quest.rewards) then "claimGoal" else "finishGoal")
        end
        return Copy.Next(quest)
    end
    if quest.status=="offer" then
        local first=quest.objectives and quest.objectives[1]
        return if first then Copy.Describe(first,true) else ""
    end
    return Copy.Next(quest)
end

function Card.Mount(quest, makeText, parent, accepted)
    local phase = makeText(if accepted then "QuestAccepted" else "QuestPhase", 15, 2)
    if accepted then phase.TextColor3=Ui.Accent end
    local goal = makeText("QuestNextObjective", 17, 3)
    goal.Font,goal.TextColor3=Enum.Font.GothamBold,Ui.Accent
    local description = makeText("QuestDescription", 15, 4)
    local final,takes,now=payouts(quest,accepted)
    local order=5
    local refresh={}
    local function section(items,name,rowName,key)
        if not hasRows(items) then return end
        local header=makeText(name,16,order)
        header.Font=Enum.Font.GothamBold
        local paint=mountItemRows(items,rowName,order,parent)
        order+=#items+1
        table.insert(refresh,function() header.Text=Copy.Get(key);paint() end)
    end
    section(final,"QuestRewards","QuestReward","finalReward")
    section(takes,"QuestExchangeTake","QuestExchangeTake","takenItems")
    section(now,"QuestExchangeGive","QuestExchangeGive","receivedNow")
    return function()
        phase.Text = if accepted then Copy.Get("accepted")
            elseif quest.status=="completed" then phrase("Задание завершено","Quest completed") else ""
        phase.Visible=phase.Text~=""
        local goalValue=goalText(quest,accepted)
        goal.Text=if goalValue~="" then Copy.Get("doGoal",goalValue) else ""
        goal.Visible=goalValue~=""
        local desc=quest.description or ""
        description.Text=desc
        description.Visible=not accepted and quest.completionMode~="instant"
            and quest.status~="completed" and quest.action~="finish_talk"
            and desc:find("%S")~=nil and desc~=quest.text
        for _, paint in ipairs(refresh) do paint() end
    end
end
return table.freeze(Card)
