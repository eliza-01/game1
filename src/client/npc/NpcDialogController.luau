--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Guide = require(script.Parent:WaitForChild("QuestDirectionGuide"))
local PromptLocalization = require(script.Parent:WaitForChild("NpcPromptLocalization"))
local Controller = {}

function Controller.Start()
    PromptLocalization.Start()
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
    local remote = remotes and remotes:WaitForChild("NpcDialogOpened", 15)
    if not remote or not remote:IsA("RemoteEvent") then return end
    local active: ScreenGui? = nil
    local textLabels: {[TextLabel | TextButton]: string} = {}
    local function translate()
        for item, key in textLabels do item.Text = Language.Translate(key) end
    end
    local function close()
        if active then active:Destroy(); active = nil end
        table.clear(textLabels)
    end
    Language.Changed:Connect(translate)
    player.CharacterRemoving:Connect(function()
        close()
        Guide.Stop()
    end)

    remote.OnClientEvent:Connect(function(data)
        if player:GetAttribute("CharacterCreationPending") then return end
        close()
        local gui = Instance.new("ScreenGui")
        gui.Name = "Game1NpcDialog"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 90
        gui.ScreenInsets = Enum.ScreenInsets.None
        gui.Parent = playerGui
        active = gui
        local overlay = Instance.new("TextButton")
        overlay.Name = "DialogOverlay"
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BackgroundColor3 = Color3.new(0, 0, 0)
        overlay.BackgroundTransparency = 0.2
        overlay.BorderSizePixel = 0
        overlay.Text = ""
        overlay.AutoButtonColor = false
        overlay.Selectable = false
        overlay.Modal = true
        overlay.Parent = gui
        local card = Instance.new("Frame")
        card.AnchorPoint = Vector2.new(0.5, 0.5)
        card.Position = UDim2.fromScale(0.5, 0.5)
        card.Size = UDim2.new(1, -28, 0, 224)
        card.BackgroundColor3 = Color3.fromRGB(20, 26, 32)
        card.Active = true
        card.Parent = gui
        local limit = Instance.new("UISizeConstraint")
        limit.MaxSize = Vector2.new(540, 224)
        limit.Parent = card
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 14)
        corner.Parent = card
        local function label(name: string, key: string, y: number, height: number, size: number): TextLabel
            local item = Instance.new("TextLabel")
            item.Name = name
            item:SetAttribute("Game1ManualLocale", true)
            item.AutoLocalize = false
            textLabels[item] = key
            item.Font = Enum.Font.GothamMedium
            item.TextColor3 = Color3.fromRGB(242, 235, 221)
            item.TextSize = size
            item.TextWrapped = true
            item.TextXAlignment = Enum.TextXAlignment.Left
            item.BackgroundTransparency = 1
            item.Position = UDim2.fromOffset(18, y)
            item.Size = UDim2.new(1, -36, 0, height)
            item.Parent = card
            return item
        end
        local icon = Instance.new("Frame")
        icon.Name = "DialogueIcon"
        icon.Position = UDim2.fromOffset(18, 10)
        icon.Size = UDim2.fromOffset(32, 32)
        icon.BackgroundTransparency = 1
        icon.Parent = card
        Icons.Mount(icon, "Dialogue", nil, 1)
        local title = label("NpcName", data.nameKey, 10, 32, 23)
        title.Position = UDim2.fromOffset(58, 10)
        title.Size = UDim2.new(1, -76, 0, 32)
        label("Dialogue", data.textKey, 46, 65, 16)
        for i, toolKey in ipairs(data.toolKeys) do
            local item = label("Tool_" .. i, toolKey, 120, 32, 14)
            item.Position = UDim2.fromOffset(18 + (i - 1) * 112, 120)
            item.Size = UDim2.fromOffset(102, 32)
            item.BackgroundTransparency = 0.25
            item.BackgroundColor3 = Color3.fromRGB(41, 47, 53)
            item.TextTransparency = 0.45
            item.TextXAlignment = Enum.TextXAlignment.Center
        end
        local button = Instance.new("TextButton")
        button.Name = "Continue"
        button:SetAttribute("Game1ManualLocale", true)
        button.AutoLocalize = false
        textLabels[button] = "quests.continue"
        button.Font = Enum.Font.GothamBold
        button.TextSize = 16
        button.TextColor3 = Color3.fromRGB(28, 25, 19)
        button.BackgroundColor3 = Color3.fromRGB(224, 185, 113)
        button.Position = UDim2.new(1, -147, 1, -54)
        button.Size = UDim2.fromOffset(129, 40)
        button.Parent = card
        local destination = data.target
        local ready = typeof(destination) == "Vector3"
        if not ready then
            local hint = label("RouteStatus", "quests.route_unavailable", 166, 42, 13)
            hint.Size = UDim2.new(1, -170, 0, 42)
        end
        button.Activated:Connect(function()
            close()
            if typeof(destination) == "Vector3" then Guide.Start(destination, data.path) end
        end)
        translate()
    end)
end

return table.freeze(Controller)
