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

-- The current shared item authority is transient. Do not mix it with a
-- persistent character profile or a separate Studio PG inventory.
local supported = Mode.SessionOwned and not Mode.Enabled
    and GameOptions.CharacterCreationSettings().enabled ~= true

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
end
local flow = Flow.Create(if supported then Catalog.questDefinitions else nil, item, stack, function(player, rewards)
    if not eligible(player, player.Character) then return false, "quest_unavailable" end
    if next(rewards) == nil then return true end
    return Items.Grant(player, rewards)
end, Order.Next, Catalog.questPresentation, function(player, take, give)
    if not eligible(player,player.Character) then return false,"quest_unavailable" end
    return Items.QuestExchange(player,take,give)
end)
local Service = {}
local started = false
local seenDeaths = setmetatable({}, {__mode="k"})
local guided = {}
local publishGuide
local function updateGuide(player, character)
    if not publishGuide then return end
    local id, stage, kind, key = flow.Navigation(player)
    local before = guided[player]
    if (before and before.id == id and before.stage == stage) or (not before and not id) then return end
    guided[player] = if id then {id=id,stage=stage} else nil
    local part = character and (character:FindFirstChild("RootCollider") or character.PrimaryPart)
    local origin = if part and part:IsA("BasePart") then part.Position else nil
    local target = if kind and key then Destination.Resolve(kind,key,origin) else nil
    publishGuide(player,flow.Revision(player),id ~= nil,target)
end

function Service.Revision(player)
    return flow.Revision(player)
end
function Service.HasNpc(npcId)
    return flow.HasNpc(npcId)
end
local function decorate(view)
    view.turnInNpc = PlacedRole.QuestName(view.turnInNpcId)
    for _, step in ipairs(view.objectives) do
        if step.type == "talk" then step.npc = PlacedRole.QuestName(step.targetId) end
    end
    return view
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
    if ok then updateGuide(player,player.Character) end
    return ok,reason
end
function Service.Start(onGuide)
    if not supported or started or next(Catalog.questDefinitions or {}) == nil then return end
    started = true
    publishGuide = onGuide
    Players.PlayerRemoving:Connect(function(player)
        flow.Remove(player)
        guided[player] = nil
    end)
    Damage.Event:Connect(function(attacker, target, _attempted, applied, killed, committedAt)
        if not killed or applied <= 0 or not attacker or type(committedAt) ~= "number"
            or target:GetAttribute("Game1MonsterRuntime") ~= true or seenDeaths[target]
            or target:GetAttribute("Game1GameplayTestOwner") ~= nil then return end
        local player = Players:GetPlayerFromCharacter(attacker)
        local slug = target:GetAttribute("MonsterQuestTargetId")
        if not player or not eligible(player, attacker) or type(slug) ~= "string" or slug == "" then return end
        seenDeaths[target] = true
        flow.Credit(player, "kill", slug, committedAt)
        updateGuide(player,player.Character)
    end)
    Items.Committed:Connect(function(player, character, acquired, committedAt)
        if eligible(player, character) then
            flow.Credit(player, "obtain", acquired, committedAt)
            updateGuide(player,character)
        end
    end)
end

return table.freeze(Service)
