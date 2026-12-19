-- Server adapters for the published quest flow. There is deliberately no progress remote.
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
local Spawns = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Flow = require(script.Parent:WaitForChild("NpcQuestFlow"))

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
end, Order.Next, Catalog.questPresentation)
local Service = {}
local started = false
local seenDeaths = setmetatable({}, {__mode="k"})

function Service.Revision(player)
    return flow.Revision(player)
end
function Service.HasNpc(npcId)
    return flow.HasNpc(npcId)
end
local function npcName(id)
    local roleId = Catalog.assignments[id]
    local role = roleId and Catalog.roles[roleId]
    local spawn = Spawns.definitions[id]
    return {nameKey=role and role.nameKey,actorKey=spawn and "actors."..spawn.assetSlug,
        fallback=spawn and spawn.name}
end
local function decorate(view)
    view.turnInNpc = npcName(view.turnInNpcId)
    for _, step in ipairs(view.objectives) do
        if step.type == "talk" then step.npc = npcName(step.targetId) end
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
function Service.Perform(player, npcId, questId, action)
    if not eligible(player, player.Character) then return false, "quest_unavailable" end
    return flow.Perform(player, npcId, questId, action, Order.Next())
end
function Service.Start()
    if not supported or started or next(Catalog.questDefinitions or {}) == nil then return end
    started = true
    Players.PlayerRemoving:Connect(flow.Remove)
    Damage.Event:Connect(function(attacker, target, _attempted, applied, killed, committedAt)
        if not killed or applied <= 0 or not attacker or type(committedAt) ~= "number"
            or target:GetAttribute("Game1MonsterRuntime") ~= true or seenDeaths[target]
            or target:GetAttribute("Game1GameplayTestOwner") ~= nil then return end
        local player = Players:GetPlayerFromCharacter(attacker)
        local slug = target:GetAttribute("MonsterQuestTargetId")
        if not player or not eligible(player, attacker) or type(slug) ~= "string" or slug == "" then return end
        seenDeaths[target] = true
        flow.Credit(player, "kill", slug, committedAt)
    end)
    Items.Committed:Connect(function(player, character, acquired, committedAt)
        if eligible(player, character) then flow.Credit(player, "obtain", acquired, committedAt) end
    end)
end

return table.freeze(Service)
