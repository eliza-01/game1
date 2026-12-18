-- Shared NPC interaction boundary. It owns prompts and access checks only.
-- Dialogs, quests and shops are separate consumers of the interaction event.
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Presentation = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local Service = {}
local DISTANCE = 10
local windowRemote: RemoteEvent?
local windowObservers: {(Player, Model?, Model, string, any) -> ()} = {}

export type TriggerContext = {
    player: Player,
    npc: Model,
    root: BasePart,
}

local function allowed(prompt: ProximityPrompt, npc: Model, root: BasePart, player: Player): boolean
    local character = player.Character
    local playerRoot = character and character:FindFirstChild("RootCollider")
    return prompt.Enabled and npc:IsDescendantOf(workspace) and character ~= nil
        and character:GetAttribute("LifeState") == "Alive"
        and playerRoot ~= nil and playerRoot:IsA("BasePart")
        and (playerRoot.Position - root.Position).Magnitude <= DISTANCE
end

local function windowEvent(): RemoteEvent
    if windowRemote then return windowRemote end
    local folder = ReplicatedStorage:WaitForChild("Game1Remotes")
    local item = Instance.new("RemoteEvent")
    item.Name = "NpcInteractionOpened"
    item.Parent = folder
    windowRemote = item
    return item
end

function Service.AfterWindowOpened(observer: (Player, Model?, Model, string, any) -> ())
    table.insert(windowObservers, observer)
end

function Service.OpenWindow(player: Player, npc: Model, windowType: string, payload: any)
    assert(type(windowType) == "string" and windowType ~= "", "window type is required")
    local character = player.Character
    windowEvent():FireClient(player, {
        windowType = windowType,
        npc = npc.Name,
        payload = payload,
    })
    for _, observer in ipairs(windowObservers) do task.defer(observer, player, character, npc, windowType, payload) end
end

function Service.Start()
    -- Create the client-facing event during boot. The client router subscribes
    -- during its startup and must not miss it because the first interaction
    -- has not happened yet.
    windowEvent()
end

function Service.IsAllowed(player: Player, npc: Model): boolean
    local root = npc.PrimaryPart or npc:FindFirstChild("HumanoidRootPart")
    local prompt = root and root:FindFirstChild(Presentation.PromptName)
    return root ~= nil and root:IsA("BasePart") and prompt ~= nil and prompt:IsA("ProximityPrompt")
        and allowed(prompt, npc, root, player)
end

function Service.Bind(npc: Model, root: BasePart, displayNameKey: string, onTriggered: (TriggerContext) -> ()): ProximityPrompt
    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = Presentation.PromptName
    prompt.Enabled = false
    prompt.Style = Enum.ProximityPromptStyle.Custom
    -- Preserve Roblox's normal mutually exclusive selection for a key.
    prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
    prompt.ActionText = ""
    prompt.ObjectText = ""
    prompt.AutoLocalize = false
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt:SetAttribute("NpcDisplayNameKey", displayNameKey)
    prompt:SetAttribute("NpcActionTextKey", Presentation.TalkKey)
    prompt.MaxActivationDistance = DISTANCE
    prompt.RequiresLineOfSight = true
    CollectionService:AddTag(prompt, Presentation.PromptTag)
    prompt.Parent = root

    local function refresh()
        prompt.Enabled = npc:GetAttribute("LifeState") == "Alive"
            and npc:GetAttribute("InCombat") ~= true
    end
    npc:GetAttributeChangedSignal("LifeState"):Connect(refresh)
    npc:GetAttributeChangedSignal("InCombat"):Connect(refresh)
    refresh()
    prompt.Triggered:Connect(function(player)
        if allowed(prompt, npc, root, player) then
            onTriggered({player = player, npc = npc, root = root})
        end
    end)
    return prompt
end

return table.freeze(Service)
