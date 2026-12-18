-- Dialogue domain: role/dialog lookup and presentation payload only.
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Localization = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("localization"):WaitForChild("LanguageContract"))
local Quest = require(script.Parent:WaitForChild("QuestService"))

local data = require(script.Parent:WaitForChild("NpcCatalog"))
local Service = {}
local function translated(key: string?): string?
    if not key then return nil end
    local text = Localization.Translate("en-us", key)
    return if text == key then nil else text
end

function Service.Role(definitionId: string): (string?, any?)
    local roleId = data.assignments[definitionId]
    return roleId, roleId and data.roles[roleId] or nil
end

function Service.Payload(definitionId: string, actorKey: string?): (any?, string?)
    local roleId, role = Service.Role(definitionId)
    if not role then return nil, nil end
    local dialog = assert(data.dialogs[role.dialog], "NPC dialog is missing")
    local quest = dialog.quest and assert(data.quests[dialog.quest], "NPC quest is missing") or nil
    return {
        roleId = roleId,
        nameKey = role.nameKey,
        actorKey = actorKey,
        displayName = Service.DisplayName(roleId, actorKey),
        textKey = dialog.textKey,
        dialogKind = dialog.kind == "service" and "service" or "story",
        questId = dialog.quest,
        targetNpcId = quest and quest.targetNpcId or nil,
        toolKeys = quest and quest.toolKeys or {},
        actions = dialog.actions or role.actions or {},
    }, roleId
end

-- Navigation is resolved only when the player opens the dialogue, not on spawn or shop choice.
function Service.WithRoute(payload: any, origin: Vector3): any
    local quest = payload.questId and data.quests[payload.questId]
    if quest then payload.path, payload.target = Quest.Route(quest, origin) end
    return payload
end

function Service.DisplayName(roleId: string, actorKey: string?): string
    local role = assert(data.roles[roleId], "NPC role is missing")
    return translated(role.nameKey) or translated(actorKey) or "NPC"
end

return table.freeze(Service)
