-- Authoritative session quest flow; ownership and engine events are injected by the adapter.
local QuestFlow = {}
local MAX_ACTIVE = 20
local JOURNAL_HISTORY = 20

local function id(value)
    return type(value) == "string" and #value <= 64
        and value:match("^[a-z0-9][a-z0-9_]*$") ~= nil
end

local function integer(value, minimum)
    return type(value) == "number" and value >= minimum and value < 2 ^ 31 and value % 1 == 0
end

local function dense(rows, limit)
    if type(rows) ~= "table" or #rows > limit then return false end
    local actual = 0
    for index in pairs(rows) do
        if not integer(index, 1) or index > #rows then return false end
        actual += 1
    end
    return actual == #rows
end

local function rewardRows(rows, supports, ceiling)
    if not dense(rows,50) then return nil end
    local items, view = {}, {}
    for _, row in ipairs(rows) do
        if type(row) ~= "table" or not integer(row.itemId,1) or not supports(row.itemId)
            or not integer(row.count,1) or (ceiling and row.count > ceiling) or items[row.itemId] then return nil end
        items[row.itemId] = row.count
        table.insert(view,table.freeze({itemId=row.itemId,count=row.count}))
    end
    return table.freeze(items),table.freeze(view)
end

local function questExchange(take, takeView, give, giveView)
    return table.freeze({take=take,give=give,preview=table.freeze({take=takeView,give=giveView})})
end

local function hasItems(plan)
    return next(plan.take) ~= nil or next(plan.give) ~= nil
end

local function finalExchange(def)
    if def.terminal then return def.objectives[#def.objectives].plan end
    return def.finishPlan
end

local function compile(ident, row, item, stack)
    if not id(ident) or type(row) ~= "table" or row.id ~= ident or (row.version ~= 1 and row.version ~= 2)
        or not id(row.giverNpcId) or not id(row.turnInNpcId or row.giverNpcId)
        or not dense(row.objectives, 100)
        or type(row.dialogs) ~= "table" or type(row.rewards) ~= "table" then return nil end
    local modern = row.version == 2
    if not modern and (row.startTakeItems ~= nil or row.finishTakeItems ~= nil) then return nil end
    local credit, cap = if modern then item else stack, if modern then 1000000 else nil
    local rewards,rewardView = rewardRows(row.rewards.items,credit,cap)
    local startItems,startView = rewardRows(if row.startItems == nil then {} else row.startItems,credit,cap)
    local startTake,startTakeView = rewardRows(if row.startTakeItems == nil then {} else row.startTakeItems,stack,cap)
    local finishTake,finishTakeView = rewardRows(if row.finishTakeItems == nil then {} else row.finishTakeItems,stack,cap)
    if not rewards or not startItems or not startTake or not finishTake then return nil end
    local startPlan = questExchange(startTake,startTakeView,startItems,startView)
    local finishPlan = questExchange(finishTake,finishTakeView,rewards,rewardView)
    local instant = row.completionMode == "instant"
    if row.completionMode ~= nil and not instant then return nil end
    if instant then
        if #row.objectives ~= 0 or not hasItems(finishPlan) or hasItems(startPlan)
            or (row.turnInNpcId or row.giverNpcId) ~= row.giverNpcId then return nil end
    elseif (not modern and #row.objectives == 0) or type(row.title) ~= "string" or not row.title:find("%S")
        or #row.title > 640 or type(row.description) ~= "string" or #row.description > 16000 then return nil end
    for key in pairs(row.rewards) do if key ~= "items" then return nil end end
    local dialogs = {}
    for _, key in ipairs({"offer", "active", "ready", "completed"}) do
        local text = row.dialogs[key]
        if text ~= nil and (type(text) ~= "string" or #text > 16000) then return nil end
        dialogs[key] = text or ""
    end
    if instant and (not dialogs.offer:find("%S") or dialogs.active:find("%S")
        or dialogs.ready:find("%S") or dialogs.completed:find("%S")) then return nil end
    local objectives, seen = {}, {}
    local turnInNpcId = row.turnInNpcId or row.giverNpcId
    local terminal = false
    for idx, step in ipairs(row.objectives) do
        if type(step) ~= "table" or not id(step.id) or seen[step.id] then return nil end
        if (step.itemActions ~= nil or step.endsQuest ~= nil) and (not modern or step.type ~= "talk") then return nil end
        seen[step.id] = true
        local entry = {id=step.id, type=step.type, count=step.count}
        if step.type == "obtain" then
            if step.targetId ~= nil then return nil end
            if step.items ~= nil then
                if step.itemId ~= nil or step.count ~= nil or not dense(step.items, 50)
                    or #step.items == 0 then return nil end
                local requirements, seenItems = {}, {}
                for _, required in ipairs(step.items) do
                    if type(required) ~= "table" or not integer(required.itemId, 1)
                        or not item(required.itemId) or not integer(required.count, 1)
                        or seenItems[required.itemId] then return nil end
                    seenItems[required.itemId] = true
                    table.insert(requirements,table.freeze({itemId=required.itemId,count=required.count}))
                end
                entry.items = table.freeze(requirements)
            else
                if not integer(step.itemId, 1) or not item(step.itemId) or not integer(step.count, 1) then return nil end
                entry.itemId = step.itemId
            end
        elseif step.type == "talk" or step.type == "kill" then
            if not id(step.targetId) or not integer(step.count, 1)
                or step.items ~= nil or step.itemId ~= nil then return nil end
            entry.targetId = step.targetId
            if step.type == "talk" and step.dialogText ~= nil then
                if type(step.dialogText) ~= "string" or #step.dialogText > 16000 then return nil end
                entry.dialogText = step.dialogText
            end
            if step.itemActions ~= nil then
                local actions = step.itemActions
                if type(actions) ~= "table" then return nil end
                for key in pairs(actions) do if key ~= "take" and key ~= "give" then return nil end end
                local take,takeView = rewardRows(if actions.take == nil then {} else actions.take,stack,cap)
                local give,giveView = rewardRows(if actions.give == nil then {} else actions.give,credit,cap)
                if not take or not give then return nil end
                local plan = questExchange(take,takeView,give,giveView)
                if hasItems(plan) then entry.plan = plan end
            end
            if step.endsQuest ~= nil then
                if step.endsQuest ~= true or idx ~= #row.objectives or hasItems(finishPlan)
                    or (row.turnInNpcId ~= nil and row.turnInNpcId ~= step.targetId) then return nil end
                entry.endsQuest = true
                terminal,turnInNpcId = true,step.targetId
            end
            if (entry.plan or entry.endsQuest) and (step.count ~= 1 or not entry.dialogText
                or not entry.dialogText:find("%S")) then return nil end
        else
            return nil
        end
        table.insert(objectives, table.freeze(entry))
    end
    -- An instant definition has no gameplay title. Older .title values may
    -- have been generated from (and clipped to) the first part of the replica.
    return table.freeze({id=ident, version=row.version, title=if instant then nil else row.title,
        description=if instant then "" else row.description,
        giverNpcId=row.giverNpcId, turnInNpcId=turnInNpcId, instant=instant,terminal=terminal,
        dialogs=table.freeze(dialogs), objectives=table.freeze(objectives),
        finishPlan=finishPlan,startPlan=startPlan,rewardView=rewardView,startView=startView})
end

local function instantTitle(entry, offer)
    local title = if type(entry) == "table" then entry.title else nil
    if type(title) ~= "string" or #title > 640 then return nil end
    title = title:match("^%s*(.-)%s*$")
    if title == "" or title:gsub("%s+"," ") == offer:match("^%s*(.-)%s*$"):gsub("%s+"," ") then return nil end
    return title
end

function QuestFlow.Create(definitions, item, stack, grant, nextOrder, presentation, exchange)
    local states, active, activeCounts, revisions, byNpc, catalog, claims = {}, {}, {}, {}, {}, {}, {}
    local instantTitles, tracking, unavailable = {}, {}, {}
    local function trackedQuest(preference)
        if preference and not preference.mutedId then return preference.order[#preference.order] end
        return nil
    end
    local captions = if type(presentation) == "table" then presentation else {}
    local function changed(owner) revisions[owner] = (revisions[owner] or 0) + 1 end
    local function register(npcId, def)
        local quests = byNpc[npcId] or {}
        quests[def.id] = def
        byNpc[npcId] = quests
    end
    for ident, raw in pairs(if type(definitions) == "table" then definitions else {}) do
        local def = compile(ident, raw, item, stack)
        if not def or (def.version == 2 and type(exchange) ~= "function") then continue end
        catalog[ident] = def
        if def.instant then instantTitles[ident] = instantTitle(captions[ident],def.dialogs.offer) end
        register(def.giverNpcId, def)
        register(def.turnInNpcId, def)
        for _, step in ipairs(def.objectives) do
            if step.type == "talk" then register(step.targetId, def) end
        end
    end
    local runtime = {}

    local function lookup(owner, ident)
        local entries = states[owner]
        return entries and entries[ident]
    end

    local function role(npcId, def, progress)
        if not progress then
            if def.giverNpcId ~= npcId then return nil end
            return if def.instant then "claim_instant" else "accept"
        end
        if progress.status == "ready" then return if def.turnInNpcId == npcId then "claim" else nil end
        local step = def.objectives[progress.stage]
        if progress.status == "active" and step.type == "talk" and step.targetId == npcId then
            return if step.endsQuest then "finish_talk" else "talk"
        end
        return nil
    end

    function runtime.Revision(owner) return revisions[owner] or 0 end

    function runtime.HasNpc(npcId)
        return byNpc[npcId] ~= nil
    end

    -- The newest accepted unfinished quest owns the one guide. Looking at an
    -- offer never changes it. An obtain step can have no geographic target.
    function runtime.Navigation(owner)
        local preference = tracking[owner]
        if preference and preference.mutedId then return nil,nil,nil,nil,true end
        local ident = trackedQuest(preference)
        local progress = ident and lookup(owner,ident)
        if not progress then return nil end
        if progress.status == "ready" then
            return ident,progress.stage,"npc",progress.definition.turnInNpcId
        end
        local step = progress.definition.objectives[progress.stage]
        if step.type == "talk" then return ident,progress.stage,"npc",step.targetId end
        if step.type == "kill" then return ident,progress.stage,"kill",step.targetId end
        return ident,progress.stage,nil,nil
    end

    local function objectiveRows(def, progress, details)
        local stage = if progress then progress.stage else 0
        local objectives = {}
        for idx, step in ipairs(def.objectives) do
            local current = if idx < stage then step.count elseif idx == stage and progress then progress.count else 0
            local itemRows
            if step.items then
                itemRows = {}
                local counts = if idx == stage and progress then progress.itemCounts else nil
                for _, requirement in ipairs(step.items) do
                    local amount = if idx < stage then requirement.count else counts and counts[requirement.itemId] or 0
                    table.insert(itemRows,{itemId=requirement.itemId,count=requirement.count,current=amount})
                end
            end
            local row = {type=step.type,targetId=step.targetId,itemId=step.itemId,items=itemRows,
                count=step.count,current=current,active=idx == stage,endsQuest=step.endsQuest,hasExchange=step.plan ~= nil}
            if details then
                row.id, row.status = step.id, if idx < stage then "completed" elseif idx == stage then "active" else "pending"
                -- Reveal actual authored exchange text on this owner's reached step, not future dialogue.
                if idx <= stage then
                    row.text = step.dialogText
                    row.exchange = if step.plan then step.plan.preview else nil
                end
            end
            table.insert(objectives,row)
        end
        return objectives
    end

    local function journalRow(progress)
        local def = progress.definition
        local index = if progress.status == "active" then progress.stage else nil
        local step = if index then def.objectives[index] else nil
        local current, goal
        if step then
            if step.items then
                current,goal=0,#step.items
                local counts=progress.itemCounts or {}
                for _, requirement in ipairs(step.items) do
                    if (counts[requirement.itemId] or 0) >= requirement.count then current += 1 end
                end
            else
                current,goal=progress.count,step.count
            end
        end
        local nextObjective = if step then {type=step.type,targetId=step.targetId,itemId=step.itemId,
            grouped=step.items ~= nil,count=goal,current=current,endsQuest=step.endsQuest,hasExchange=step.plan ~= nil} else nil
        return {id=def.id,title=def.title,presentationTitle=instantTitles[def.id],
            completionMode=if def.instant then "instant" else nil,status=progress.status,
            objectiveIndex=index,objectiveTotal=#def.objectives,currentCount=current,currentGoal=goal,
            currentObjective=nextObjective,turnInNpcId=if progress.status=="ready" then def.turnInNpcId else nil}
    end

    function runtime.Journal(owner)
        local running, history = {}, {}
        for _, progress in pairs(states[owner] or {}) do
            table.insert(if progress.status == "completed" then history else running, progress)
        end
        local preference=tracking[owner]
        local top=trackedQuest(preference)
        local function newest(a,b)
            if a.journalOrder == b.journalOrder then return a.definition.id < b.definition.id end
            return a.journalOrder > b.journalOrder
        end
        table.sort(running,function(a,b)
            if a.definition.id == top then return b.definition.id ~= top end
            if b.definition.id == top then return false end
            if a.status ~= b.status then return a.status == "ready" end
            return newest(a,b)
        end)
        table.sort(history,newest)
        local quests={}
        for _, progress in ipairs(running) do table.insert(quests,journalRow(progress)) end
        for index=1,math.min(#history,JOURNAL_HISTORY) do table.insert(quests,journalRow(history[index])) end
        return {ready=true,revision=runtime.Revision(owner),trackedQuestId=top,quests=quests,
            trackingRevision=if preference then preference.revision else 0,
            trackingMuted=preference ~= nil and preference.mutedId ~= nil,
            activeTotal=#running,completedTotal=#history}
    end

    function runtime.JournalDetail(owner, ident)
        if not id(ident) then return nil end
        local progress = lookup(owner,ident)
        if not progress then return nil end
        local def = progress.definition
        local row = journalRow(progress)
        row.description = def.description
        row.objectives = objectiveRows(def,progress,true)
        row.turnInNpcId = def.turnInNpcId
        row.startItems = def.startView
        local terminal = if def.terminal then def.objectives[#def.objectives] else nil
        local finalPlan = finalExchange(def)
        row.rewards = if finalPlan then finalPlan.preview.give else {}
        if finalPlan and hasItems(finalPlan) then row.finishExchange = finalPlan.preview end
        if terminal then row.turnInText = if progress.stage >= #def.objectives then terminal.dialogText else nil
        elseif def.instant then row.turnInText = def.dialogs.offer
        elseif progress.status == "completed" and def.dialogs.completed:find("%S") then row.turnInText = def.dialogs.completed
        else row.turnInText = def.dialogs.ready end
        return row
    end

    function runtime.Track(owner, ident)
        if not id(ident) then return false,"quest_unavailable" end
        local progress=lookup(owner,ident)
        local preference=tracking[owner]
        if not progress or progress.status == "completed" or not preference then return false,"quest_unavailable" end
        local order=preference.order
        local index=table.find(order,ident)
        if not index then return false,"quest_unavailable" end
        if preference.mutedId or index ~= #order then
            if index ~= #order then
                table.remove(order,index)
                table.insert(order,ident)
            end
            preference.mutedId = nil
            preference.revision += 1
            changed(owner)
        end
        return true
    end

    function runtime.Untrack(owner, ident, expected)
        if not id(ident) or not integer(expected,1) then return false,"quest_unavailable" end
        local progress=lookup(owner,ident)
        local preference=tracking[owner]
        if not progress or progress.status == "completed" or not preference then return false,"quest_unavailable" end
        -- Only an exact replay of the current close is idempotent. A prior
        -- click cannot mute the same quest again after a later explicit Track.
        if preference.mutedId == ident and preference.revision == expected + 1 then return true end
        if preference.revision ~= expected or trackedQuest(preference) ~= ident then return false,"quest_state_changed" end
        preference.mutedId = ident
        preference.revision += 1
        changed(owner)
        return true
    end

    function runtime.View(owner, npcId, ident)
        local def = catalog[ident]
        if not def or (unavailable[owner] and unavailable[owner][ident]) then return nil end
        local progress = lookup(owner, ident)
        if not progress and def.giverNpcId ~= npcId then return nil end
        if progress and progress.definition ~= def then return nil end -- never reinterpret an accepted revision
        local action = role(npcId, def, progress)
        if not action and npcId ~= def.giverNpcId and npcId ~= def.turnInNpcId
            and (not progress or progress.lastTalkNpcId ~= npcId) then return nil end
        local status = if progress then progress.status else "offer"
        local stage = if progress then progress.stage else 0
        local objectives = objectiveRows(def,progress,false)
        local text = def.dialogs[status]
        if status == "completed" and def.terminal then text = "" end
        local interaction, stageId, actionPlan
        if action == "talk" or action == "finish_talk" then
            local step = def.objectives[stage]
            text,stageId,actionPlan = step.dialogText or text,step.id,step.plan
            if step.plan then interaction = step.plan.preview end
        elseif action == "accept" then
            actionPlan = def.startPlan
            if def.version == 2 and hasItems(actionPlan) then interaction = actionPlan.preview end
        elseif action == "claim" or action == "claim_instant" then
            actionPlan = def.finishPlan
            if (action == "claim" and def.version == 2 and hasItems(actionPlan))
                or (action == "claim_instant" and next(actionPlan.take) ~= nil) then
                interaction = actionPlan.preview
            end
        end
        -- These are previews from sealed server plans, not proof of receipt.
        -- One final CTA may already be showing the same payout as the final reward.
        local finalPlan = finalExchange(def)
        local payoutIsFinal = action == "finish_talk" or action == "claim" or action == "claim_instant"
        return {id=def.id,title=def.title,presentationTitle=instantTitles[def.id],
            description=def.description,status=status,text=text,turnInNpcId=def.turnInNpcId,
            action=action,actionStageId=stageId,exchange=interaction,
            completionMode=if def.instant then "instant" else nil,objectives=objectives,
            rewards=def.rewardView,startItems=if status == "offer" then def.startView else nil,
            finalRewards=if finalPlan then finalPlan.preview.give else def.rewardView,
            actionPayout=if actionPlan then actionPlan.preview.give else nil,
            actionPayoutIsFinal=payoutIsFinal}
    end

    function runtime.Options(owner, npcId)
        local result = {}
        for ident in pairs(byNpc[npcId] or {}) do
            local v = runtime.View(owner, npcId, ident)
            if v then table.insert(result,v) end
        end
        table.sort(result, function(a,b) return a.id < b.id end)
        return result
    end

    local function advanceStage(progress, at)
        progress.stage += 1
        progress.count, progress.itemCounts = 0, nil
        progress.startedAt = at
        if progress.stage > #progress.definition.objectives then progress.status = "ready" end
    end

    local function advance(progress, amount, at)
        local step = progress.definition.objectives[progress.stage]
        progress.count = math.min(step.count, progress.count + amount)
        if progress.count == step.count then advanceStage(progress, at) end
    end

    local function creditItems(progress, requirements, acquired, at)
        local counts = progress.itemCounts or {}
        local updated, complete = false, true
        for _, requirement in ipairs(requirements) do
            local itemId = requirement.itemId
            local amount = counts[itemId] or 0
            local delta = acquired[itemId]
            if amount < requirement.count and integer(delta, 1) then
                amount = math.min(requirement.count, amount + delta)
                counts[itemId], updated = amount, true
            end
            if amount < requirement.count then complete = false end
        end
        if updated then
            progress.itemCounts = counts
            if complete then advanceStage(progress, at) end
        end
        return updated
    end

    local function commitOnce(owner, def, prior, plan, kind)
        if not plan or not hasItems(plan) then return true end
        local ident = def.id
        local inFlight = claims[owner] or {}
        if inFlight[ident] then return false,"quest_state_changed" end
        inFlight[ident], claims[owner] = kind, inFlight
        local called, ok, reason
        if def.version == 2 then
            called,ok,reason = pcall(exchange,owner,plan.take,plan.give)
        else
            called,ok,reason = pcall(grant,owner,plan.give)
        end
        if claims[owner] ~= inFlight or lookup(owner, ident) ~= prior then return false,"quest_state_changed" end
        inFlight[ident] = nil
        if next(inFlight) == nil then claims[owner] = nil end
        if not called or not ok then return false,if called then reason else "quest_unavailable" end
        return true
    end

    local function complete(owner, ident, progress, at)
        progress.status,progress.journalOrder = "completed",at
        active[owner][ident] = nil
        activeCounts[owner] = (activeCounts[owner] or 1) - 1
        local preference = tracking[owner]
        if preference then
            local prior = trackedQuest(preference)
            local index = table.find(preference.order,ident)
            if index then table.remove(preference.order,index) end
            if prior ~= trackedQuest(preference) then preference.revision += 1 end
        end
    end

    function runtime.Perform(owner, npcId, ident, expected, at, expectedStage)
        local def = catalog[ident]
        local progress = lookup(owner, ident)
        if not def or (unavailable[owner] and unavailable[owner][ident]) or (progress and progress.definition ~= def)
            or role(npcId, def, progress) ~= expected then return false, "quest_state_changed" end
        if expected == "accept" then
            local count = activeCounts[owner] or 0
            for _, pending in pairs(claims[owner] or {}) do if pending == "accept" then count += 1 end end
            if count >= MAX_ACTIVE then return false, "too_many_active" end
            local startedAt = at
            if hasItems(def.startPlan) then
                if type(nextOrder) ~= "function" then return false,"quest_unavailable" end
                local ok,reason = commitOnce(owner,def,nil,def.startPlan,"accept")
                if not ok then return false,reason end
                -- The source-item grant never counts as an acquisition after Accept,
                -- even when Roblox defers its delivery until after this call returns.
                startedAt = nextOrder()
            end
            local entries, running = states[owner] or {}, active[owner] or {}
            local progress = {definition=def, status=if #def.objectives == 0 then "ready" else "active",
                stage=1, count=0, startedAt=startedAt,journalOrder=at}
            entries[ident] = progress
            if progress.status == "active" then running[ident] = progress end
            states[owner], active[owner], activeCounts[owner] = entries, running, (activeCounts[owner] or 0) + 1
            local preference = tracking[owner] or {order={},revision=0}
            table.insert(preference.order,ident)
            if not preference.mutedId then preference.revision += 1 end
            tracking[owner] = preference
            changed(owner)
            return true
        elseif expected == "talk" or expected == "finish_talk" then
            local step = progress.definition.objectives[progress.stage]
            if step.id ~= expectedStage then return false,"quest_state_changed" end
            if step.plan then
                if type(nextOrder) ~= "function" then return false,"quest_unavailable" end
                local ok,reason = commitOnce(owner,def,progress,step.plan,"talk")
                if not ok then return false,reason end
                -- A stage payment/grant happens before its successor opens,
                -- even if delivery of the committed-inventory signal is deferred.
                at = nextOrder()
            end
            progress.lastTalkNpcId = npcId
            advance(progress,1,at)
            if step.endsQuest then complete(owner,ident,progress,at)
            elseif progress.status == "ready" then active[owner][ident] = nil end
            changed(owner)
            return true
        elseif expected == "claim" or expected == "claim_instant" then
            local ok,reason = commitOnce(owner,def,progress,def.finishPlan,"claim")
            if not ok then return false,reason end
            if progress then
                complete(owner,ident,progress,at)
            else
                -- An instant offer has no quest log entry before a successful grant.
                local entries = states[owner] or {}
                entries[ident] = {definition=def,status="completed",stage=1,journalOrder=at}
                states[owner] = entries
            end
            changed(owner)
            return true
        end
        return false, "quest_state_changed"
    end

    function runtime.Credit(owner, kind, event, at)
        local running = active[owner]
        if not running then return end
        for ident, progress in pairs(running) do
            if progress.status ~= "active" or at <= progress.startedAt then continue end
            local step = progress.definition.objectives[progress.stage]
            if step.type ~= kind then continue end
            local updated = false
            if kind == "obtain" and step.items then
                updated = creditItems(progress,step.items,event,at)
            else
                local amount = if kind == "kill" then (if step.targetId == event then 1 else 0)
                    elseif kind == "obtain" then event[step.itemId] or 0 else 0
                if integer(amount, 1) then advance(progress,amount,at);updated = true end
            end
            if updated then
                if progress.status == "ready" then running[ident] = nil end
                changed(owner)
            end
        end
    end

    -- Save only primitive progress, never live definitions, engine objects or
    -- an inventory grant. A restored active stage gets a fresh event boundary.
    function runtime.Snapshot(owner)
        local rows = {}
        for ident, progress in pairs(states[owner] or {}) do
            local def = progress.definition
            local step = if progress.status=="active" then def.objectives[progress.stage] else nil
            local counts = {}
            for itemId, count in pairs(progress.itemCounts or {}) do table.insert(counts,{itemId=itemId,count=count}) end
            table.sort(counts,function(a,b) return a.itemId<b.itemId end)
            table.insert(rows,{id=ident,version=def.version,status=progress.status,stage=progress.stage,
                stageId=step and step.id,count=progress.count or 0,itemCounts=counts,lastTalkNpcId=progress.lastTalkNpcId,
                journalOrder=progress.journalOrder or 0})
        end
        for _, row in pairs(unavailable[owner] or {}) do table.insert(rows,row) end
        table.sort(rows,function(a,b) if a.journalOrder==b.journalOrder then return a.id<b.id end return a.journalOrder<b.journalOrder end)
        -- Rebase ordering across server lifetimes; old server event serials must not leak into the new session.
        for i,row in ipairs(rows) do rows[i] = table.clone(row); rows[i].journalOrder=i end
        local preference=tracking[owner]
        return {schemaVersion=1,rows=rows,order=if preference then table.clone(preference.order) else {},mutedId=preference and preference.mutedId}
    end
    function runtime.Restore(owner, saved)
        saved = saved or {schemaVersion=1,rows={},order={}}
        if type(saved)~="table" or saved.schemaVersion~=1 or not dense(saved.rows,5000) or not dense(saved.order,MAX_ACTIVE)
            or (saved.mutedId~=nil and not id(saved.mutedId)) then return false,"quest_save_invalid" end
        local entries,running,blocked,seen={},{},{},{}
        local count=0
        for _, row in ipairs(saved.rows) do
            if type(row)~="table" or not id(row.id) or seen[row.id] or not integer(row.version,1)
                or (row.status~="active" and row.status~="ready" and row.status~="completed")
                or not integer(row.stage,1) or not integer(row.count,0) or not integer(row.journalOrder,0)
                or not dense(row.itemCounts or {},50) or (row.stageId~=nil and not id(row.stageId))
                or (row.lastTalkNpcId~=nil and not id(row.lastTalkNpcId)) then return false,"quest_save_invalid" end
            seen[row.id]=true
            local def=catalog[row.id]
            local step=def and def.objectives[row.stage]
            if not def or (row.status~="completed" and (row.version~=def.version
                or (row.status=="active" and (not step or step.id~=row.stageId))
                or (row.status=="ready" and row.stage~=#def.objectives+1))) then
                -- A changed/retired quest remains reserved; never silently restart it or pay its reward twice.
                blocked[row.id]=row
                continue
            end
            local amounts={}
            if row.status=="active" then
                if row.count>=step.count then return false,"quest_save_invalid" end
                for _, v in ipairs(row.itemCounts or {}) do
                    if type(v)~="table" or not integer(v.itemId,1) or not integer(v.count,1) or amounts[v.itemId] then return false,"quest_save_invalid" end
                    local limit
                    for _, req in ipairs(step.items or {}) do if req.itemId==v.itemId then limit=req.count;break end end
                    if not limit or v.count>limit then return false,"quest_save_invalid" end
                    amounts[v.itemId]=v.count
                end
            end
            local progress={definition=def,status=row.status,stage=if row.status=="completed" then #def.objectives+1 else row.stage,
                count=if row.status=="active" then row.count else 0,itemCounts=if next(amounts) then amounts else nil,
                lastTalkNpcId=row.lastTalkNpcId,startedAt=nextOrder(),journalOrder=nextOrder()}
            entries[row.id]=progress
            if row.status~="completed" then count+=1 end
            if row.status=="active" then running[row.id]=progress end
        end
        if count>MAX_ACTIVE then return false,"quest_save_invalid" end
        local preference={order={},revision=(tracking[owner] and tracking[owner].revision or 0)+1}
        local tracked={}
        for _, ident in ipairs(saved.order) do
            if not id(ident) or tracked[ident] then return false,"quest_save_invalid" end
            tracked[ident]=true
            if entries[ident] and entries[ident].status~="completed" then table.insert(preference.order,ident) end
        end
        if saved.mutedId and entries[saved.mutedId] and entries[saved.mutedId].status~="completed" then preference.mutedId=saved.mutedId end
        states[owner],active[owner],activeCounts[owner],claims[owner],tracking[owner],unavailable[owner]=entries,running,count,nil,preference,blocked
        changed(owner) -- monotonically invalidate old UI revisions when switching characters
        return true
    end
    function runtime.Remove(owner)
        states[owner], active[owner], activeCounts[owner], revisions[owner], claims[owner], tracking[owner], unavailable[owner] = nil, nil, nil, nil, nil, nil, nil
    end

    return table.freeze(runtime)
end

return table.freeze(QuestFlow)
