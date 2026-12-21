-- Player-death choices are shown only after the terminal pose; the server decides
-- availability and revalidates the requested destination before spawning.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))

local FullScreenLayer = require(script.Parent.Parent:WaitForChild("FullScreenLayer"))

local Controller = {}
local started = false
local localPlayer = Players.LocalPlayer
local screenGui: ScreenGui? = nil
local townButton: TextButton? = nil
local homeButton: TextButton? = nil
local titleLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local boundCharacter: Model? = nil
local characterConnections = {}
local invoking: string? = nil
local statusKey: string? = nil
local requestRespawn
local curtain: Frame? = nil
local coverGeneration = 0
local awaitingReplacement: Model? = nil

local function endCover()
    coverGeneration += 1
    awaitingReplacement = nil
    if curtain then curtain.Visible = false end
end

local function beginCover(previous: Model?)
    if not curtain then return end
    coverGeneration += 1
    local ticket = coverGeneration
    awaitingReplacement = previous
    curtain.Visible = true
    task.delay(20, function()
        if coverGeneration ~= ticket then return end
        warn("[game1][animation-life] return curtain timeout; visual readiness not confirmed")
        endCover()
    end)
end

local function updateCover(character: Model?)
    if not curtain or not curtain.Visible or not character or character == awaitingReplacement then return end
    if character:GetAttribute("RevivePoseReady") == true then endCover() end
end

local function disconnectCharacter()
    for _, connection in ipairs(characterConnections) do
        connection:Disconnect()
    end
    table.clear(characterConnections)
    boundCharacter = nil
end

local function ensureGui()
    if screenGui and screenGui.Parent then
        return
    end
    local playerGui = localPlayer:WaitForChild("PlayerGui")
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1DeathRespawn"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 250
    gui.Enabled = true
    gui.Parent = playerGui

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.AnchorPoint = Vector2.new(0.5, 1)
    frame.Position = UDim2.fromScale(0.5, 0.88)
    frame.Size = UDim2.fromOffset(250, 88)
    frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
    frame.BackgroundTransparency = 0.12
    frame.BorderSizePixel = 0
    frame.Visible = false
    frame.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = frame

    local title = Instance.new("TextLabel")
    title.Name = "DeathTitle"
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(10, 7)
    title.Size = UDim2.new(1, -20, 0, 22)
    title.Font = Enum.Font.GothamMedium
    title.AutoLocalize = false
    title:SetAttribute("Game1ManualLocale", true)
    title.TextColor3 = Color3.fromRGB(230, 230, 235)
    title.TextSize = 15
    title.Parent = frame

    local function addButton(name: string, destination: string, y: number, color: Color3)
        local button = Instance.new("TextButton")
        button.Name = name
        button.Position = UDim2.fromOffset(10, y)
        button.Size = UDim2.new(1, -20, 0, 44)
        button.BackgroundColor3 = color
        button.BorderSizePixel = 0
        button.Font = Enum.Font.GothamBold
        button.TextColor3 = Color3.fromRGB(255, 255, 255)
        button.TextSize = 15
        button.AutoLocalize = false
        button:SetAttribute("Game1ManualLocale", true)
        button.Parent = frame

        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 5)
        buttonCorner.Parent = button
        button.Activated:Connect(function() requestRespawn(destination) end)
        return button
    end
    townButton = addButton("ReturnToTown", "square", 34, Color3.fromRGB(64, 72, 92))
    homeButton = addButton("ReturnHome", "home", 84, Color3.fromRGB(50, 58, 75))
    homeButton.Visible = false
    titleLabel = title

    local status = Instance.new("TextLabel")
    status.Name = "Status"
    status.BackgroundTransparency = 1
    status.Position = UDim2.new(0, 10, 1, -37)
    status.Size = UDim2.new(1, -20, 0, 32)
    status.TextWrapped = true
    status.AutoLocalize = false
    status:SetAttribute("Game1ManualLocale", true)
    status.Font = Enum.Font.Gotham
    status.Text = ""
    status.TextColor3 = Color3.fromRGB(230, 120, 120)
    status.TextSize = 12
    status.Visible = false
    status.Parent = frame

    local transition = Instance.new("Frame")
    transition.Name = "ReturnTransition"
    transition.Size = UDim2.fromScale(1, 1)
    transition.BackgroundColor3 = Color3.fromRGB(12, 17, 21)
    transition.BorderSizePixel = 0
    transition.Active = true
    transition.Visible = false
    transition.Parent = FullScreenLayer.Create(gui, "Game1ReturnCurtain", gui.DisplayOrder - 1)
    curtain = transition
    screenGui = gui
    statusLabel = status
end

local function updateVisibility()
    ensureGui()
    local panel = screenGui and screenGui:FindFirstChild("Panel")
    if not panel or not panel:IsA("Frame") then
        return
    end
    local character = boundCharacter
    local visible = character ~= nil
        and character.Parent ~= nil
        and tostring(character:GetAttribute("LifeState") or "") == "DeathIdle"
        and character:GetAttribute("ReturnToTownAvailable") == true
    local hasHome = visible and character:GetAttribute("ReturnHomeAvailable") == true
    panel.Visible = visible and invoking == nil
    panel.Size = UDim2.fromOffset(250, 88 + (if hasHome then 50 else 0) + (if statusKey then 34 else 0))
    titleLabel.Text = Language.Translate("hud.death")
    townButton.Text = Language.Translate("hud.town")
    townButton.Active = panel.Visible
    homeButton.Text = Language.Translate("hud.return_home")
    homeButton.Visible = hasHome
    homeButton.Active = panel.Visible and hasHome
    statusLabel.Visible = statusKey ~= nil
    statusLabel.Text = if statusKey then Language.Translate(statusKey) else ""
end

local ERROR_KEYS = {
    unavailable = "hud.respawn_retry",
    destination_unavailable = "hud.respawn_destination_unavailable",
    destination_ambiguous = "hud.respawn_destination_unavailable",
    destination_blocked = "hud.respawn_destination_blocked",
    retry = "hud.respawn_retry",
}

requestRespawn = function(destination: string)
    local requestCharacter = boundCharacter
    if invoking or not requestCharacter or requestCharacter:GetAttribute("LifeState") ~= "DeathIdle"
        or requestCharacter:GetAttribute("ReturnToTownAvailable") ~= true
        or (destination == "home" and requestCharacter:GetAttribute("ReturnHomeAvailable") ~= true) then return end
    invoking = destination
    statusKey = nil
    beginCover(requestCharacter)
    updateVisibility()
    local requestGeneration = coverGeneration
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes")
    local remote = remotes:WaitForChild("ReturnToTown") :: RemoteFunction
    local ok, accepted, reason = pcall(function()
        return remote:InvokeServer(destination, requestCharacter)
    end)
    if not ok or accepted ~= true then
        if boundCharacter ~= requestCharacter then return end
        if requestGeneration == coverGeneration then endCover() end
        invoking = nil
        statusKey = (if ok then ERROR_KEYS[reason] else nil) or "hud.respawn_retry"
        updateVisibility()
    end
end

local function bindCharacter(character: Model?)
    disconnectCharacter()
    invoking = nil
    statusKey = nil
    if not character then
        updateVisibility()
        return
    end
    boundCharacter = character
    table.insert(characterConnections, character:GetAttributeChangedSignal("LifeState"):Connect(updateVisibility))
    table.insert(characterConnections, character:GetAttributeChangedSignal("RevivePoseReady"):Connect(function()
        if boundCharacter == character then updateCover(character) end
    end))
    updateCover(character)
    table.insert(characterConnections, character:GetAttributeChangedSignal("ReturnToTownAvailable"):Connect(updateVisibility))
    table.insert(characterConnections, character:GetAttributeChangedSignal("ReturnHomeAvailable"):Connect(updateVisibility))
    table.insert(characterConnections, character.Destroying:Connect(function()
        if boundCharacter == character then
            disconnectCharacter()
            updateVisibility()
        end
    end))
    updateVisibility()
end

function Controller.Start()
    if started then
        return
    end
    started = true
    ensureGui()
    Language.Changed:Connect(updateVisibility)
    localPlayer.CharacterAdded:Connect(function(character)
        bindCharacter(character)
    end)
    localPlayer.CharacterRemoving:Connect(function(character)
        if boundCharacter == character then
            disconnectCharacter()
            updateVisibility()
        end
    end)
    if localPlayer.Character then
        task.defer(bindCharacter, localPlayer.Character)
    else
        updateVisibility()
    end
end

return table.freeze(Controller)
