-- Compatibility facade for the legacy module name.
-- Ownership is split across Interaction, Dialog, Quest and Shop domains.
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Interaction = require(script.Parent:WaitForChild("NpcInteractionService"))
local Dialog = require(script.Parent:WaitForChild("DialogService"))
local Shop = require(script.Parent:WaitForChild("ShopService"))
local Capabilities = require(script.Parent:WaitForChild("NpcCapabilityRegistry"))
local Policy = require(script.Parent:WaitForChild("NpcInteractionPolicy"))
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local PlacedRole = require(script.Parent:WaitForChild("NpcPlacedRole"))
local AuthoredQuest = require(script.Parent:WaitForChild("NpcQuestRuntime"))

local Presentation = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local Service = {}
local destinations: {[string]: boolean} = {}
for _, quest in pairs(Catalog.quests or {}) do
    if type(quest.targetNpcId) == "string" and quest.targetNpcId ~= "" then
        destinations[quest.targetNpcId] = true
    end
end
local remote: RemoteEvent?
local selectRemote: RemoteEvent?
local journalRemote: RemoteFunction?
local sessions: {[Player]: {character: Model?, npc: Model, definitionId: string, origin: Vector3, payload: any, view: any, questRevision: number, actions: {[string]: any}, expiresAt: number}} = {}
local present: (Player, Model, string, Vector3, any, string?, string?, string?) -> ()

local function event(): RemoteEvent
    if remote then return remote end
    local folder = ReplicatedStorage:WaitForChild("Game1Remotes")
    local item = Instance.new("RemoteEvent")
    item.Name = "NpcDialogOpened"
    item.Parent = folder
    remote = item
    return item
end

local function selectionEvent(): RemoteEvent
    if selectRemote then return selectRemote end
    local folder = ReplicatedStorage:WaitForChild("Game1Remotes")
    local item = Instance.new("RemoteEvent")
    item.Name = "NpcInteractionSelect"
    item.Parent = folder
    selectRemote = item
    Players.PlayerRemoving:Connect(function(player) sessions[player] = nil end)
    item.OnServerEvent:Connect(function(player, token)
        if type(token) ~= "string" then return end
        local session = sessions[player]
        if not session or session.character ~= player.Character or session.expiresAt <= os.clock() then
            sessions[player] = nil
            return
        end
        local action = session.actions[token]
        -- The client sends a per-option token, never an arbitrary capability.
        if not action or not Interaction.IsAllowed(player, session.npc) then return end
        sessions[player] = nil
        if action.type == "authored_quest_view" or action.type == "authored_quest_act" or action.type == "authored_quest_back" then
            local reason
            if action.type == "authored_quest_act" then
                local ok, failure = AuthoredQuest.Perform(player,session.definitionId,action.questId,action.intent,action.stageId)
                if ok and (action.intent == "claim_instant" or action.intent == "finish_talk") then
                    event():FireClient(player,{kind="authored_quest_reply",id=token,close=true})
                    return
                end
                if not ok then reason = failure end
            end
            present(player, session.npc, session.definitionId, session.origin, session.payload,
                action.questId, token, reason)
            return
        end
        if action.type == "quest_continue" then
            local payload = session.payload
            Dialog.WithRoute(payload, session.origin)
            event():FireClient(player, {kind = "quest_result", id = token, status = "navigation",
                path = payload.path, target = payload.target, targetNpcId = payload.targetNpcId})
            return
        end
        Capabilities.Dispatch(player, session.npc, action)
    end)
    return item
end

local function authoredChoice(view: any, actionType: string): any
    return {type=actionType,questId=view.id,label=if view.completionMode == "instant" then view.presentationTitle else view.title,
        questStatus=view.status,questCompletionMode=view.completionMode}
end

present = function(player, npc, definitionId, origin, current, questId, replyId, reason)
    local actions, shopTitles, shopIcons = {}, {}, {}
    for _, action in ipairs(current.actions) do
        if type(action) == "table" and action.type == "open_shop" then
            local title, iconKey = Shop.GetTitle(action.shopId)
            if title then table.insert(actions, action);shopTitles[action] = title;shopIcons[action] = iconKey end
        else
            table.insert(actions,action)
        end
    end
    local questViews = AuthoredQuest.Options(player, definitionId)
    if #actions > 0 then
        for i = #questViews, 1, -1 do
            if questViews[i].status == "completed" then table.remove(questViews,i) end
        end
    end
    local quest = if questId then AuthoredQuest.View(player, definitionId, questId) else nil
    if not replyId and not quest and #actions == 0 and #questViews == 1 then quest = questViews[1] end
    local basics = table.clone(current)
    basics.actions = actions
    local decision = Policy.Resolve(basics)
    if decision.mode == "direct" and #questViews == 0 and not replyId then
        Capabilities.Dispatch(player, npc, decision.options[1])
        return
    end
    local function send(view)
        if replyId then
            event():FireClient(player,{kind="authored_quest_reply",id=replyId,view=view,reason=reason})
        else
            event():FireClient(player,view)
        end
    end
    if not quest and #questViews == 0 and decision.mode == "dialog" then
        basics.npcDefinitionId=definitionId
        basics.character=player.Character
        send(Dialog.WithRoute(basics, origin))
        return
    end
    local offered = {}
    if quest then
        if quest.action then
            table.insert(offered,{type="authored_quest_act",questId=quest.id,intent=quest.action,
                stageId=quest.actionStageId,hasExchange=quest.exchange ~= nil})
        end
        if #actions > 0 or #questViews > 1 then table.insert(offered,{type="authored_quest_back"}) end
    else
        if current.questId ~= nil then table.insert(offered,{type="quest_continue",labelKey=Presentation.ContinueKey}) end
        for _, view in ipairs(questViews) do table.insert(offered,authoredChoice(view,"authored_quest_view")) end
        for _, action in ipairs(decision.options) do table.insert(offered,action) end
    end
    local sessionToken = HttpService:GenerateGUID(false)
    local options = {}
    local indexed: {[string]: any} = {}
    for index, action in ipairs(offered) do
        local token = sessionToken .. ":" .. tostring(index)
        indexed[token] = action
        table.insert(options, {id=token,type=action.type,iconKey=shopIcons[action],label=shopTitles[action] or action.label,
            labelKey=if action.type ~= "open_shop" then action.labelKey else nil,
            questIntent=action.intent,questStatus=action.questStatus,questCompletionMode=action.questCompletionMode,
            questHasExchange=action.hasExchange})
    end
    local public = {npcDefinitionId=definitionId, interactionId=sessionToken, character=player.Character,
        nameKey=current.nameKey, actorKey=current.actorKey, displayName=current.displayName,
        textKey=current.textKey, questId=current.questId, targetNpcId=current.targetNpcId,
        toolKeys=current.toolKeys, options=options, authoredQuest=quest, questFailure=reason}
    sessions[player] = {character=player.Character, origin=origin, npc=npc, definitionId=definitionId,
        payload=current, view=public, actions=indexed, questRevision=AuthoredQuest.Revision(player),
        expiresAt=os.clock()+30}
    send(public)
end

function Service.Bind(npc: Model, root: BasePart, definitionId: string?, record: any?): boolean
    local identity = PlacedRole.Resolve(definitionId,npc:GetAttribute("NpcSlug"),record)
    local roleId = identity.dialogRoleId
    -- Replace any inherited wrapper metadata before publishing this actor.
    npc:SetAttribute("NpcRoleId", roleId)
    npc:SetAttribute("NpcDisplayNameKey", identity.nameKey)
    npc:SetAttribute("NpcActorNameKey", identity.actorKey)
    npc:SetAttribute("NpcDisplayName", identity.fallback)
    npc:SetAttribute("NpcTitleKey", identity.titleKey)
    npc:SetAttribute("NpcTitle", identity.title)

    if not definitionId or (not roleId and not AuthoredQuest.HasNpc(definitionId)) then return false end
    Interaction.Bind(npc, root, identity.nameKey or identity.actorKey or "", function(context)
        local current
        if roleId then
            local payload, currentRole = Dialog.Payload(definitionId, identity.actorKey)
            if currentRole ~= roleId then return end
            current = payload
        end
        if not current then
            if #AuthoredQuest.Options(context.player, definitionId) == 0 then return end
            current = {actions={}}
        end
        current.nameKey, current.actorKey, current.displayName = identity.nameKey, identity.actorKey, identity.fallback
        local previous=sessions[context.player]
        if destinations[definitionId] then
            -- Reaching the authorized prompt ends the route even if the NPC
            -- offers a choice. Shop opening still exclusively completes the quest.
            event():FireClient(context.player, {kind = "quest_route_reached",
                targetNpcId = definitionId, character = context.player.Character})
        end
        if previous and previous.npc==context.npc and previous.character==context.player.Character
            and previous.expiresAt>os.clock() and previous.questRevision==AuthoredQuest.Revision(context.player) then
            -- An engine re-trigger must not replace the live option tokens.
            -- After closing, a real prompt can still reopen this same offer.
            previous.origin=context.root.Position
            event():FireClient(context.player,previous.view)
            return
        end
        sessions[context.player]=nil
        present(context.player,context.npc,definitionId,context.root.Position,current,nil,nil,nil)
    end)
    return true
end

local function startJournal()
    if journalRemote then return end
    local folder = ReplicatedStorage:WaitForChild("Game1Remotes")
    local remote = Instance.new("RemoteFunction")
    remote.Name = "NpcQuestJournal"
    remote.OnServerInvoke = function(player, action, ident, expectedTracking)
        return AuthoredQuest.JournalRequest(player, action, ident, expectedTracking)
    end
    remote.Parent = folder
    journalRemote = remote
end

function Service.Start()
    local opened = event()
    AuthoredQuest.Start(function(player: Player, revision: number, tracking: boolean, target: Vector3?, muted: boolean)
        opened:FireClient(player,{kind="authored_quest_guide",revision=revision,tracking=tracking,target=target,muted=muted})
    end,function(player: Player,revision: number)
        opened:FireClient(player,{kind="authored_quest_journal",revision=revision})
    end)
    startJournal()
    Interaction.Start()
    selectionEvent()
end
return table.freeze(Service)
