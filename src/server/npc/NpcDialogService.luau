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
local PurchaseQuest = require(script.Parent:WaitForChild("PurchaseQuestProgress"))
local Tutorial = require(script.Parent:WaitForChild("PurchaseQuestTutorial"))
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))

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
local sessions: {[Player]: {character: Model?, npc: Model, definitionId: string, origin: Vector3, payload: any, view: any, actions: {[string]: any}, expiresAt: number}} = {}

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
        if action.type == "quest_continue" then
            local payload = session.payload
            local status, reason = PurchaseQuest.Accept(player, session.character, session.definitionId, payload.questId)
            if player.Character ~= session.character then return end
            Tutorial.NoteResult(player,session.character,payload.questId,status)
            if status == "accepted" or status == "navigation" then Dialog.WithRoute(payload, session.origin) end
            event():FireClient(player, {kind = "quest_result", id = token, status = status, failure = reason,
                path = payload.path, target = payload.target, targetNpcId = payload.targetNpcId})
            return
        end
        Capabilities.Dispatch(player, session.npc, action)
    end)
    return item
end

function Service.Bind(npc: Model, root: BasePart, definitionId: string): boolean
    local roleId, role = Dialog.Role(definitionId)
    if not role or not roleId then return false end
    local slug = npc:GetAttribute("NpcSlug")
    local actorKey = if type(slug) == "string" and slug ~= "" then "actors." .. slug else nil
    npc:SetAttribute("NpcRoleId", roleId)
    npc:SetAttribute("NpcDisplayName", Dialog.DisplayName(roleId, actorKey))
    npc:SetAttribute("NpcDisplayNameKey", role.nameKey)
    npc:SetAttribute("NpcActorNameKey", actorKey)
    Interaction.Bind(npc, root, role.nameKey, function(context)
        local current, currentRole = Dialog.Payload(definitionId, actorKey)
        if not current or currentRole ~= roleId then return end
        local previous=sessions[context.player]
        if destinations[definitionId] then
            -- Reaching the authorized prompt ends the route even if the NPC
            -- offers a choice. Shop opening still exclusively completes the quest.
            event():FireClient(context.player, {kind = "quest_route_reached",
                targetNpcId = definitionId, character = context.player.Character})
        end
        if previous and previous.npc==context.npc and previous.character==context.player.Character
            and previous.expiresAt>os.clock() then
            -- An engine re-trigger must not replace the live option tokens.
            -- After closing, a real prompt can still reopen this same offer.
            previous.origin=context.root.Position
            event():FireClient(context.player,previous.view)
            return
        end
        sessions[context.player]=nil
        -- Keep only shop actions that can actually open. Labels come from the same
        -- authored shop record used at dispatch, not from action localization.
        local actions, shopTitles = {}, {}
        for _, action in ipairs(current.actions) do
            if type(action) == "table" and action.type == "open_shop" then
                local title = Shop.GetTitle(action.shopId)
                if title then
                    table.insert(actions, action)
                    shopTitles[action] = title
                end
            else
                table.insert(actions, action)
            end
        end
        current.actions = actions
        local decision = Policy.Resolve(current)
        if decision.mode == "direct" then
            Capabilities.Dispatch(context.player, context.npc, decision.options[1])
            return
        end
        local purchaseQuest = current.questId ~= nil and PurchaseQuest.Configured(current.questId)
        if decision.mode == "choice" or purchaseQuest then
            local rewards = if purchaseQuest then Tutorial.Rewards(context.player,context.player.Character,current.questId) else nil
            local sessionToken = HttpService:GenerateGUID(false)
            local options = {}
            local indexed: {[string]: any} = {}
            if current.questId ~= nil then
                table.insert(decision.options, 1, {type = "quest_continue", labelKey = Presentation.ContinueKey,
                    acceptsPurchase = rewards ~= nil and #rewards > 0 and PurchaseQuest.CanOffer(current.questId)})
            end
            for index, action in ipairs(decision.options) do
                local optionToken = sessionToken .. ":" .. tostring(index)
                indexed[optionToken] = action
                table.insert(options, {
                    id = optionToken,
                    type = action.type,
                    label = shopTitles[action],
                    labelKey = if action.type ~= "open_shop" then action.labelKey else nil,
                    acceptsPurchase = if action.type == "quest_continue" then action.acceptsPurchase else nil,
                })
            end
            local public = {npcDefinitionId=definitionId, interactionId=sessionToken, character=context.player.Character,
                nameKey=current.nameKey, actorKey=current.actorKey, displayName=current.displayName,
                textKey=current.textKey, questId=current.questId, targetNpcId=current.targetNpcId,
                toolKeys=if purchaseQuest then nil else current.toolKeys,
                purchaseTutorial=purchaseQuest, questRewards=rewards, options=options}
            sessions[context.player] = {
                character = context.player.Character,
                origin = context.root.Position,
                npc = context.npc,
                definitionId = definitionId,
                payload = current,
                view = public,
                actions = indexed,
                expiresAt = os.clock() + 30,
            }
            event():FireClient(context.player,public)
            return
        end
        current.npcDefinitionId=definitionId
        current.character=context.player.Character
        event():FireClient(context.player, Dialog.WithRoute(current, context.root.Position))
    end)
    return true
end

function Service.Start()
    Interaction.Start()
    PurchaseQuest.Start()
    event()
    selectionEvent()
end
return table.freeze(Service)
