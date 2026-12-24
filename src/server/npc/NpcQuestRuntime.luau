-- Server adapters for the published quest flow. Guidance is output-only.
local Players = game:GetService("Players")
local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local icons = shared:WaitForChild("items")
local ItemCatalog = require(icons:WaitForChild("ItemCatalog"))
local Kind = require(icons:WaitForChild("OwnershipKind"))
local GameOptions = require(shared:WaitForChild("GameOptions"))
local server = script.Parent.Parent
local Order = require(server:WaitForChild("ServerEventOrder"))
local inventory = server:WaitForChild("inventory")
local Mode = require(inventory:WaitForChild("StudioEconomyMode"))
local Items = require(inventory:WaitForChild("ItemInventoryService"))
local Damage = require(server:WaitForChild("combat"):WaitForChild("ActorDamageSignals"))
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local PlacedRole = require(script.Parent:WaitForChild("NpcPlacedRole"))
local Flow = require(script.Parent:WaitForChild("NpcQuestFlow"))
local Destination = require(script.Parent:WaitForChild("QuestGuideDestination"))

-- Both ordinary world entry paths use the same inventory authority. The
-- optional PG debug adapter remains separate and cannot mutate world quests.
local rosterOwned = Mode.RosterOwned == true
local Profiles = if rosterOwned then require(server:WaitForChild("character"):WaitForChild("CharacterCreationProfileStore")) else nil
local supported = Mode.SessionOwned and not Mode.Enabled
    and (GameOptions.CharacterCreationSettings().enabled ~= true or rosterOwned)
local function profileFor(player,character)
    if not rosterOwned or not character then return nil end
    local record=Profiles.Get(player)
    return if record and character:GetAttribute("Game1GameplayProfileId")==record.id then record else nil
end

local function template(id)
    local item = ItemCatalog.Get(id)
    if not item or item.retired == true or (item.kind == "currency" and not Mode.SessionGoldItemId) then return nil end
    return item
end
local function item(id)
    local value = template(id)
    return Kind.IsStack(value) or Kind.IsUnique(value)
end
local function stack(id)
    local value = template(id)
    return Kind.IsStack(value) and type(value.maxStack) == "number" and value.maxStack >= 1
end
local function eligible(player, character)
    return supported and player.Parent == Players and character ~= nil and player.Character == character
        and character.Parent ~= nil and character:GetAttribute("LifeState") == "Alive"
        and player:GetAttribute("Game1GameplayTestActive") ~= true
        and character:GetAttribute("Game1GameplayTestOwner") == nil
        and (not rosterOwned or (profileFor(player,character)~=nil and Profiles.Ready(player) and player:GetAttribute("CharacterCreationPending")~=true))
end
local flow = Flow.Create(if supported then Catalog.questDefinitions else nil, item, stack, function(player, rewards)
    if not eligible(player, player.Character) then return false, "quest_unavailable" end
    if next(rewards) == nil then return true end
    return Items.Grant(player, rewards, false, "quest")
end, Order.Next, Catalog.questPresentation, function(player, take, give)
    if not eligible(player,player.Character) then return false,"quest_unavailable" end
    return Items.QuestExchange(player,take,give)
end)
local Service = {}
local started = false
local seenDeaths = setmetatable({}, {__mode="k"})
local guided = {}
local notified, journalBudget = {}, {}
local publishGuide, publishJournal
local function updateGuide(player, character)
    if not publishGuide then return end
    local id, stage, kind, key, muted = flow.Navigation(player)
    muted = muted == true
    local before = guided[player]
    if (before and before.id == id and before.stage == stage and before.muted == muted)
        or (not before and not id and not muted) then return end
    guided[player] = if id or muted then {id=id,stage=stage,muted=muted} else nil
    local part = character and (character:FindFirstChild("RootCollider") or character.PrimaryPart)
    local origin = if part and part:IsA("BasePart") then part.Position else nil
    local target = if kind and key then Destination.Resolve(kind,key,origin) else nil
    publishGuide(player,flow.Revision(player),id ~= nil,target,muted)
end

local function publishState(player,character)
    local record=profileFor(player,character)
    if record then record.gameplayQuests=flow.Snapshot(player) end
    local revision=flow.Revision(player)
    if publishJournal and revision > (notified[player] or 0) then
        notified[player]=revision
        publishJournal(player,revision)
    end
    updateGuide(player,character)
end

function Service.PrepareProfile(player,character)
    if not rosterOwned or not supported then return false,"quest_unavailable" end
    local record=profileFor(player,character)
    if not record then return false,"profile_reload_required" end
    local ok,reason=flow.Restore(player,record.gameplayQuests)
    if ok then
        record.gameplayQuests=flow.Snapshot(player)
        -- Force the next profile projection to clear an old guide, even if the
        -- new character has no tracked quest.
        guided[player]={id="@profile-transition"}
    end
    return ok,reason
end
function Service.ProfileEntered(player,character)
    if profileFor(player,character) then publishState(player,character) end
end
function Service.Revision(player)
    return flow.Revision(player)
end
function Service.HasNpc(npcId)
    return flow.HasNpc(npcId)
end
local function decorateObjective(step)
    if step.type == "talk" then step.npc = PlacedRole.QuestName(step.targetId) end
end
local function decorate(view)
    if view.turnInNpcId then view.turnInNpc = PlacedRole.QuestName(view.turnInNpcId) end
    for _, step in ipairs(view.objectives or {}) do decorateObjective(step) end
    if view.currentObjective then decorateObjective(view.currentObjective) end
    return view
end
local function journal(player)
    local snapshot = flow.Journal(player)
    for _, row in ipairs(snapshot.quests) do decorate(row) end
    return snapshot
end
function Service.Options(player, npcId)
    if not eligible(player, player.Character) then return {} end
    local views = flow.Options(player, npcId)
    for _, view in ipairs(views) do decorate(view) end
    return views
end
function Service.View(player, npcId, questId)
    if not eligible(player, player.Character) then return nil end
    local view = flow.View(player, npcId, questId)
    return if view then decorate(view) else nil
end
function Service.Perform(player, npcId, questId, action, stageId)
    if not eligible(player, player.Character) then return false, "quest_unavailable" end
    local ok,reason = flow.Perform(player, npcId, questId, action, Order.Next(), stageId)
    if ok then publishState(player,player.Character) end
    return ok,reason
end
local function journalReadable(player)
    local character=player.Character
    return supported and player.Parent == Players and player:GetAttribute("Game1GameplayTestActive") ~= true
        and (not character or character:GetAttribute("Game1GameplayTestOwner") == nil)
        and (not rosterOwned or (profileFor(player,character)~=nil and Profiles.Ready(player) and player:GetAttribute("CharacterCreationPending")~=true))
end
local function journalRequestAllowed(player)
    local now=os.clock()
    local state=journalBudget[player]
    if not state then
        journalBudget[player]={time=now,tokens=15}
        return true
    end
    local tokens=math.min(16,state.tokens+math.max(0,now-state.time)*8)
    state.time=now
    if tokens < 1 then state.tokens=tokens;return false end
    state.tokens=tokens-1
    return true
end
function Service.JournalRequest(player,action,ident,expectedTracking)
    if not journalReadable(player) then
        return {ready=false,revision=0,quests={},activeTotal=0,completedTotal=0,error="journal_unavailable"}
    end
    local revision=flow.Revision(player)
    if (action == "snapshot" and ident ~= nil)
        or (action ~= "snapshot" and action ~= "detail" and action ~= "track" and action ~= "untrack")
        or (action ~= "snapshot" and (type(ident) ~= "string" or #ident > 64))
        or (action == "untrack" and (type(expectedTracking) ~= "number" or expectedTracking % 1 ~= 0
            or expectedTracking < 1 or expectedTracking >= 2 ^ 31))
        or (action ~= "untrack" and expectedTracking ~= nil) then
        return {ready=true,revision=revision,error="journal_request_invalid"}
    end
    if not journalRequestAllowed(player) then return {ready=true,revision=revision,error="journal_busy"} end
    if action == "detail" then
        local row=flow.JournalDetail(player,ident)
        return {ready=true,revision=revision,quest=if row then decorate(row) else nil,
            error=if row then nil else "quest_unavailable"}
    end
    if action == "track" or action == "untrack" then
        local ok,reason
        if not eligible(player,player.Character) then ok,reason=false,"quest_unavailable"
        elseif action == "track" then ok,reason=flow.Track(player,ident)
        else ok,reason=flow.Untrack(player,ident,expectedTracking) end
        if ok then publishState(player,player.Character) end
        local snapshot=journal(player)
        snapshot.ok,snapshot.error=ok,reason
        return snapshot
    end
    return journal(player)
end
function Service.Start(onGuide,onJournal)
    if not supported or started then return end
    started = true
    publishGuide,publishJournal = onGuide,onJournal
    Players.PlayerRemoving:Connect(function(player)
        flow.Remove(player)
        guided[player],notified[player],journalBudget[player] = nil,nil,nil
    end)
    if next(Catalog.questDefinitions or {}) == nil then return end
    Damage.Event:Connect(function(attacker, target, _attempted, applied, killed, committedAt)
        if not killed or applied <= 0 or not attacker or type(committedAt) ~= "number"
            or target:GetAttribute("Game1MonsterRuntime") ~= true or seenDeaths[target]
            or target:GetAttribute("Game1GameplayTestOwner") ~= nil then return end
        local player = Players:GetPlayerFromCharacter(attacker)
        local slug = target:GetAttribute("MonsterQuestTargetId")
        if not player or not eligible(player, attacker) or type(slug) ~= "string" or slug == "" then return end
        seenDeaths[target] = true
        flow.Credit(player, "kill", slug, committedAt)
        publishState(player,player.Character)
    end)
    Items.Committed:Connect(function(player, character, acquired, committedAt)
        if eligible(player, character) then
            flow.Credit(player, "obtain", acquired, committedAt)
            publishState(player,character)
        end
    end)
end

return table.freeze(Service)
