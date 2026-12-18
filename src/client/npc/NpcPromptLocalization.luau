--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Prompts = {}
local Text = require(script.Parent:WaitForChild("NpcText"))
local Presentation = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local TAG = Presentation.PromptTag
local started = false

function Prompts.Labels(prompt: ProximityPrompt): (string, string)
    local action = prompt:GetAttribute("NpcActionTextKey")
    local key = prompt:GetAttribute("NpcDisplayNameKey")
    local npc = prompt:FindFirstAncestorOfClass("Model")
    local displayName = npc and npc:GetAttribute("NpcDisplayName")
    local actorKey = npc and npc:GetAttribute("NpcActorNameKey")
    return Text.Phrase(action, Text.Phrase(Presentation.TalkKey, "Talk")), Text.Name(key, actorKey, displayName)
end

function Prompts.Start()
    if started then return end
    started = true
    local watches: {[Instance]: {RBXScriptConnection}} = {}
    local function translate(prompt: Instance)
        if not prompt:IsA("ProximityPrompt") then return end
        prompt.ActionText, prompt.ObjectText = Prompts.Labels(prompt)
    end
    local function attach(prompt: Instance)
        if watches[prompt] then return end
        watches[prompt]={}
        for _, name in ipairs({"NpcDisplayNameKey","NpcActionTextKey"}) do
            table.insert(watches[prompt],prompt:GetAttributeChangedSignal(name):Connect(function() translate(prompt) end))
        end
        translate(prompt)
    end
    CollectionService:GetInstanceAddedSignal(TAG):Connect(attach)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(prompt)
        local watch = watches[prompt]
        if not watch then return end
        for _, connection in ipairs(watch) do connection:Disconnect() end
        watches[prompt]=nil
    end)
    for _, prompt in CollectionService:GetTagged(TAG) do attach(prompt) end
    Language.Changed:Connect(function()
        for prompt in watches do translate(prompt) end
    end)
end

return table.freeze(Prompts)
