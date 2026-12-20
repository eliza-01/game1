-- Fixed journal copy and labels; authored names still use the common NPC/item localization.
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Items = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local Copy = {}

local words = {
    heading={"Журнал квестов","Quest log"},
    assignment={"Задание: %s","Quest: %s"},
    doGoal={"Выполни: %s","Do: %s"},
    finalReward={"Награда","Reward"},
    takenItems={"Заберут","You'll hand over"},
    receivedNow={"Сейчас выдадут","You'll receive now"},
    exchangeItems={"Обменяй предметы","Exchange items"},
    handOverItems={"Передай предметы","Hand over items"},
    takeItems={"Забери предметы","Collect items"},
    claimGoal={"Забери награду","Claim the reward"},
    finishGoal={"Заверши задание","Finish the quest"},
    accepted={"Квест принят","Quest accepted"},
    ok={"Хорошо","Okay"},
    moreBelow={"Ещё ниже ↓","More below ↓"},
    completedRequirements={"Получено видов: %s","Item types collected: %s"},
    loading={"Загружаем квесты…","Loading quests…"},
    detailLoading={"Загружаем подробности…","Loading details…"},
    empty={"Квестов пока нет. Поговори с NPC, чтобы взять задание.","No quests yet. Talk to an NPC to pick up a quest."},
    unavailable={"Журнал недоступен в этом режиме.","The quest log isn't available in this mode."},
    retry={"Повторить","Try again"},
    connection={"Не удалось обновить журнал.","Couldn't update the quest log."},
    detailFailed={"Не удалось загрузить подробности.","Couldn't load quest details."},
    noTitle={"Без названия","Untitled quest"},
    instant={"Диалог с выдачей","Reward dialogue"},
    ready={"К сдаче","Ready to turn in"},
    active={"В работе","In progress"},
    completed={"Завершён","Completed"},
    completedList={"Завершённые","Completed"},
    pending={"Дальше","Upcoming"},
    current={"Текущая цель","Current objective"},
    tracked={"Отслеживается","Tracking"},
    track={"Отслеживать","Track"},
    untrack={"Не отслеживать","Untrack"},
    untrackFailed={"Не удалось выключить отслеживание.","Couldn't stop tracking the quest."},
    trackFailed={"Не удалось сменить отслеживаемый квест.","Couldn't change the tracked quest."},
    objectives={"Цели","Objectives"},
    turnIn={"Сдать: %s","Turn in to: %s"},
    rewards={"Награда за завершение","Completion rewards"},
    costs={"Передать при сдаче","Required at turn-in"},
    kill={"Победи: %s","Defeat: %s"},
    obtain={"Получить: %s","Obtain: %s"},
    obtainGroup={"Получить предметы","Obtain items"},
    talk={"Поговори: %s","Talk to: %s"},
    step={"Этап %d/%d","Step %d/%d"},
    history={"Показаны последние %d из %d завершённых.","Showing the latest %d of %d completed quests."},
}

local function ru() return Language.Current() == "ru-ru" end
function Copy.Get(key, ...)
    local text=words[key][if ru() then 1 else 2]
    return if select("#",...)>0 then string.format(text,...) else text
end

function Copy.Title(quest)
    local instant = quest.completionMode == "instant"
    local title = if instant then quest.presentationTitle else quest.title
    if type(title)=="string" and title:find("%S") then return title end
    return Copy.Get(if instant then "instant" else "noTitle")
end

function Copy.Item(id)
    local item = Items.Get(id)
    if not item then return "#" .. tostring(id),"" end
    return Text.Phrase("items."..item.slug,item.name or item.slug),item.slug
end

function Copy.Npc(value)
    if type(value) ~= "table" then return nil end
    return Text.Name(value.nameKey,value.actorKey,value.fallback)
end

function Copy.Objective(step)
    local kind = step.type
    if kind == "obtain" then
        if type(step.items) == "table" or step.grouped then return Copy.Get("obtainGroup") end
        return Copy.Get("obtain",Copy.Item(step.itemId))
    end
    if kind == "talk" then return Copy.Get("talk",Copy.Npc(step.npc) or "NPC") end
    if kind == "kill" and type(step.targetId) == "string" then
        local id = step.targetId
        local monster = Balance.Monster(id)
        local name = if monster then (if ru() then monster.nameRu or monster.nameEn else monster.nameEn) else nil
        return Copy.Get("kill",name or Text.Phrase("actors."..id,id))
    end
    return Copy.Get("current")
end

function Copy.Count(current, count)
    if type(current) ~= "number" or type(count) ~= "number" or count < 1 then return "" end
    return string.format("%d/%d",current,count)
end
-- UI progress is quantitative only. Binary conversation and hand-in use status.
function Copy.Progress(step, preview)
    if step.type~="kill" and step.type~="obtain" then return "" end
    if preview then
        return if type(step.count)=="number" and step.count>1 then "×"..step.count else ""
    end
    local qty=Copy.Count(step.current,step.count)
    if step.grouped and qty~="" then return Copy.Get("completedRequirements",qty) end
    return qty
end

function Copy.Goal(step,preview)
    local objective=Copy.Objective(step)
    local qty=Copy.Progress(step,preview)
    return if qty~="" then objective.."  "..qty else objective
end

function Copy.Describe(step,preview)
    if not step.items or #step.items==0 then return Copy.Goal(step,preview) end
    local names={}
    for i, row in ipairs(step.items) do
        if i>2 then break end
        local name=Copy.Item(row.itemId)
        local qty=if preview then "×"..row.count else Copy.Count(row.current,row.count)
        table.insert(names,name.." "..qty)
    end
    local rest=if #step.items>2 then "…" else ""
    return Copy.Objective(step)..": "..table.concat(names,", ")..rest
end

function Copy.Next(quest)
    if quest.status=="ready" then
        local npc=Copy.Npc(quest.turnInNpc)
        return if npc then Copy.Get("turnIn",npc) else Copy.Get("ready")
    end
    for _, step in ipairs(quest.objectives or {}) do
        if step.active then return Copy.Describe(step,false) end
    end
    return ""
end
return table.freeze(Copy)
