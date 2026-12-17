--!strict
local CollectionService = game:GetService("CollectionService")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Prompts = {}
local TAG = "Game1NpcDialogPrompt"

function Prompts.Start()
    local watches: {[Instance]: RBXScriptConnection} = {}
    local function translate(prompt: Instance)
        if not prompt:IsA("ProximityPrompt") then return end
        local key = prompt:GetAttribute("NpcDisplayNameKey")
        prompt.ActionText = Language.Translate("quests.talk")
        prompt.ObjectText = if type(key) == "string" and Language.Has(key) then Language.Translate(key) else ""
    end
    local function attach(prompt: Instance)
        if watches[prompt] then return end
        watches[prompt] = prompt:GetAttributeChangedSignal("NpcDisplayNameKey"):Connect(function()
            translate(prompt)
        end)
        translate(prompt)
    end
    CollectionService:GetInstanceAddedSignal(TAG):Connect(attach)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(prompt)
        local watch = watches[prompt]
        if watch then watch:Disconnect(); watches[prompt] = nil end
    end)
    for _, prompt in CollectionService:GetTagged(TAG) do attach(prompt) end
    Language.Changed:Connect(function()
        for prompt in watches do translate(prompt) end
    end)
end

return table.freeze(Prompts)
