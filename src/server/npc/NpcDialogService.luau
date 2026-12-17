--!strict
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Localization = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("localization"):WaitForChild("LanguageContract"))
local Destination = require(script.Parent:WaitForChild("NpcQuestDestination"))
local data = HttpService:JSONDecode((script.Parent.Parent:WaitForChild("QuestDialogData") :: StringValue).Value)
assert(data.schemaVersion == 2, "Unsupported quests and dialogs catalog")

local Service = {}
local DISTANCE = 10
local remote: RemoteEvent?

local function event(): RemoteEvent
    if remote then return remote end
    local folder = ReplicatedStorage:WaitForChild("Game1Remotes")
    local item = Instance.new("RemoteEvent")
    item.Name = "NpcDialogOpened"
    item.Parent = folder
    remote = item
    return item
end

function Service.Bind(npc: Model, root: BasePart, definitionId: string): boolean
    local roleId = data.assignments[definitionId]
    if not roleId then return false end
    local role = assert(data.roles[roleId], "NPC role is missing")
    local dialog = assert(data.dialogs[role.dialog], "NPC dialog is missing")
    local quest = assert(data.quests[dialog.quest], "NPC dialog quest is missing")
    npc:SetAttribute("NpcRoleId", roleId)
    npc:SetAttribute("NpcDisplayName", Localization.Translate("en-us", role.nameKey))
    npc:SetAttribute("NpcDisplayNameKey", role.nameKey)
    local transport = event()
    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "Game1NpcDialog"
    prompt.ActionText = ""
    prompt.ObjectText = ""
    prompt.AutoLocalize = false
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt:SetAttribute("NpcDisplayNameKey", role.nameKey)
    CollectionService:AddTag(prompt, "Game1NpcDialogPrompt")
    prompt.MaxActivationDistance = DISTANCE
    prompt.RequiresLineOfSight = true
    prompt.Parent = root
    local function refresh()
        prompt.Enabled = npc:GetAttribute("LifeState") == "Alive" and npc:GetAttribute("InCombat") ~= true
    end
    npc:GetAttributeChangedSignal("LifeState"):Connect(refresh)
    npc:GetAttributeChangedSignal("InCombat"):Connect(refresh)
    refresh()
    prompt.Triggered:Connect(function(player)
        local character = player.Character
        local playerRoot = character and character:FindFirstChild("RootCollider")
        if not prompt.Enabled or not npc:IsDescendantOf(workspace) or not character
            or character:GetAttribute("LifeState") ~= "Alive" or not playerRoot or not playerRoot:IsA("BasePart")
            or (playerRoot.Position - root.Position).Magnitude > DISTANCE then return end
        local target = Destination.Resolve(quest, root.Position)
        if not target then warn("[game1][quest] no destination configured or NPC spawn for " .. dialog.quest) end
        local path = {}
        for _, point in ipairs(quest.route and quest.route.path or {}) do
            table.insert(path, Vector3.new(table.unpack(point)))
        end
        transport:FireClient(player, {nameKey = role.nameKey, textKey = dialog.textKey,
            toolKeys = quest.toolKeys, target = if #path >= 2 then path[#path] else target, path = path})
    end)
    return true
end

Service.Start = event
return table.freeze(Service)
