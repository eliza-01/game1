--!strict
-- One compact, consistent prompt for every authored house interaction.
-- The server owns prompt/action state; client groups E/F into one badge.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local TextService = game:GetService("TextService")
local GuiService = game:GetService("GuiService")
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local CameraController = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CameraController"))

local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileHudLayout"))
local UiSettings = require(script.Parent:WaitForChild("UiPresentationSettings"))
local ResourceFeedback = require(script.Parent:WaitForChild("FloatingResourceFeedback"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Contract = require(Shared:WaitForChild("world"):WaitForChild("HouseSocketContract"))
local CampfireContract = require(Shared:WaitForChild("world"):WaitForChild("CampfireSocketContract"))
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local player = Players.LocalPlayer
local Controller = {}
local started = false
local Registry = require(script.Parent:WaitForChild("SocketSpatialRegistry"))
-- One panel per selected socket: screen-right desktop dock / mobile thumb dock.
local visible: {[Attachment]: LayerCollector} = {}
local visibleSignature: {[Attachment]: string} = {}

-- Campfire interaction is a separate Location-domain contract; the House
-- registry must never treat fire_socket as a House socket.
local CAMPFIRE_DEFINITION = CampfireContract.Fire
local WINDMILL_DEFINITION = table.freeze({
    name = "windmill_door_handle_socket", role = "windmill_door", interact = true,
})
local function definitionFor(prompt: ProximityPrompt): any?
    if prompt:GetAttribute("Game1SocketDomain") == "campfire" then
        return if prompt:GetAttribute("Game1SocketName") == "fire_socket" then CAMPFIRE_DEFINITION else nil
    end
    if prompt:GetAttribute("Game1SocketDomain") == "windmill" then
        return if prompt:GetAttribute("Game1SocketName") == WINDMILL_DEFINITION.name
            then WINDMILL_DEFINITION else nil
    end
    local name = prompt:GetAttribute("Game1HouseSocketName")
    return if typeof(name) == "string" then Contract.Get(name) else nil
end

local function configurePrompt(prompt: ProximityPrompt): any?
    local definition = definitionFor(prompt)
    if not definition then return nil end
    prompt.MaxActivationDistance = 0
    return definition
end

local function removePromptView(_prompt: ProximityPrompt, socket: Attachment)
    local gui = visible[socket]
    if gui then gui:Destroy(); visible[socket] = nil; visibleSignature[socket] = nil end
end

local function rounded(parent: Instance, radiusPixels: number)
    local item = Instance.new("UICorner")
    item.CornerRadius = UDim.new(0, radiusPixels)
    item.Parent = parent
end

-- E and F at the same socket are represented as ONE panel. Both actions
-- remain individual server-authored action descriptors.
local function availableActions(socket: Attachment, selected: ProximityPrompt): {ProximityPrompt}
    local actions: {ProximityPrompt} = {}
    local root = SpatialRoot.Get(player)
    if not root then return actions end
    for _, name in {"Game1HouseInteraction", "Game1HouseInteractionAlternate"} do
        local prompt = socket:FindFirstChild(name)
        if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
            table.insert(actions, prompt)
        end
    end
    -- Stable partition: lock precedes door; other E/F actions keep authored order.
    if #actions == 2 then
        local first = actions[1]:GetAttribute("Game1InteractionIcon")
        local second = actions[2]:GetAttribute("Game1InteractionIcon")
        if first ~= "LockOpen" and first ~= "LockClosed" and (second == "LockOpen" or second == "LockClosed") then
            actions[1], actions[2] = actions[2], actions[1]
        end
    end
    return actions
end

local function keyOwned(): boolean
    return player:GetAttribute("Game1HouseTestKeyOwned") ~= false
end

local function actionLabel(action: string): string
    local localized = Language.FromSource(action)
    local escaped = localized:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    local color = if keyOwned() then "#4DD8A8" else "#FF6E6E"
    local token = Language.Translate("hud.key")
    local first, last = nil, nil
    if token then first, last = string.find(escaped, token, 1, true) end
    if first and last then
        return string.sub(escaped, 1, first - 1) .. '<font color="' .. color .. '">' .. token .. '</font>'
            .. string.sub(escaped, last + 1)
    end
    return escaped
end

local function signature(actions: {ProximityPrompt}): string
    local parts = {if keyOwned() then "own" else "lost", if SpatialRoot.IsCustom(player) then "custom" else "native"}
    for _, prompt in actions do
        table.insert(parts, prompt.KeyboardKeyCode.Name .. "=" .. prompt.ActionText .. ":" .. tostring(prompt:GetAttribute("Game1InteractionIcon")))
    end
    return table.concat(parts, "|")
end

-- Both keyboard shortcuts and mobile action buttons use the same server-owned
-- socket contract. The server checks distance, offered action and cooldown.
local nearestCustomPrompt
local function requestAction(prompt: ProximityPrompt)
    if UiInputGuard.IsWorldSuspended() then return end
    if not prompt.Enabled or not prompt:IsDescendantOf(Workspace) then return end
    local root = SpatialRoot.Get(player)
    if not root then return end
    local socket = prompt.Parent
    if not socket or not socket:IsA("Attachment") then return end
    local selected = nearestCustomPrompt(root)
    if not selected or selected.Parent ~= socket then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    local cursor, viewport = CameraController.CursorPoint(), camera.ViewportSize
    local ray = camera:ViewportPointToRay(viewport.X * cursor.X, viewport.Y * cursor.Y)
    local key = prompt.KeyboardKeyCode.Name
    if key ~= "E" and key ~= "F" then return end
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    local domain = prompt:GetAttribute("Game1SocketDomain")
    local remoteName = if domain == "campfire" then "CampfireSocketInteract"
        else if domain == "windmill" then "WindmillSocketInteract" else "HouseSocketInteract"
    local remote = folder and folder:FindFirstChild(remoteName)
    if remote and remote:IsA("RemoteEvent") then
        remote:FireServer(socket, key, ray.Origin, ray.Direction)
    end
end

-- One exact USE/AIM path for both character types. No world occlusion ray.
nearestCustomPrompt = function(root: BasePart): ProximityPrompt?
    local candidates = Registry.Query(root.Position, "interaction")
    local camera = Workspace.CurrentCamera
    if not camera or #candidates == 0 then return nil end
    local cursor, viewport = CameraController.CursorPoint(), camera.ViewportSize
    local ray = camera:ViewportPointToRay(viewport.X * cursor.X, viewport.Y * cursor.Y)
    local selected, best = nil, math.huge
    for _, entry in ipairs(candidates) do
        if not Registry.Use(entry,root.Position) then continue end
        local hit=Registry.Aim(entry,ray.Origin,ray.Direction)
        if hit == nil then continue end
        for prompt, definition in pairs(entry.prompts) do
            if definition.interact and prompt.Enabled and prompt.Parent==entry.socket then
                if hit < best or (hit==best and selected and prompt.KeyboardKeyCode==Enum.KeyCode.E
                    and selected.KeyboardKeyCode~=Enum.KeyCode.E) then
                    selected,best=prompt,hit
                end
            end
        end
    end
    return selected
end

local function makeGui(socket: Attachment, actions: {ProximityPrompt}): LayerCollector
    local touch = UiSettings.ActiveDevice() == "mobile"
    local cfg = UiSettings.Current().interaction
    -- One input layout for desktop and mobile. Unlike the old BillboardGui,
    -- this never overlaps the world reticle/camera at the socket position.
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1HousePrompt"
    gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
    gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
    gui.DisplayOrder = 16
    gui.ResetOnSpawn = false
    local rowHeight = math.max(if touch then 52 else 44, cfg.fontPx + 19)
    local panelHeight = 12 + #actions * rowHeight
    local iconOnly = true
    for _, prompt in actions do
        if typeof(prompt:GetAttribute("Game1InteractionIcon")) ~= "string" then iconOnly = false; break end
    end
    local panelWidth = if iconOnly then rowHeight + 12 else cfg.widthPx
    if touch and iconOnly then gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end
    gui.Parent = player:WaitForChild("PlayerGui")
    local background = Instance.new("Frame")
    background.Name = "Panel"
    background.BackgroundColor3 = Color3.fromRGB(18, 24, 31)
    background.BackgroundTransparency = if iconOnly then 1 else 0.06
    background.BorderSizePixel = 0
    background.Parent = gui
    local layoutIcons: (() -> ())? = nil
    if touch and iconOnly then
        local function layout()
            local area = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
            local safe = area.Max - area.Min
            local bounds = MobileLayout.InteractionIcons(safe.X, safe.Y, rowHeight)
            background.AnchorPoint = Vector2.new(1, 1)
            background.Size = UDim2.fromOffset(bounds.width, bounds.size)
            background.Position = UDim2.new(1, -bounds.x + cfg.offsetXPx, 1, -bounds.y + cfg.offsetYPx)
            for index, prompt in ipairs(actions) do
                local button = background:FindFirstChild("InteractionAction_" .. prompt.KeyboardKeyCode.Name)
                if button and button:IsA("GuiObject") then
                    button.Size = UDim2.fromOffset(bounds.size, bounds.size)
                    local slot = MobileLayout.InteractionIconSlot(prompt:GetAttribute("Game1InteractionIcon"), index)
                    button.Position = UDim2.fromOffset(slot * (bounds.size + bounds.gap), 0)
                end
            end
        end
        gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
        local insetConnection = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout)
        gui.Destroying:Once(function() insetConnection:Disconnect() end)
        layoutIcons = layout
    elseif touch then
        local function layout()
            local bounds = MobileLayout.Context(gui.AbsoluteSize.X, gui.AbsoluteSize.Y, panelHeight)
            background.AnchorPoint = Vector2.new(1, 1)
            background.Size = UDim2.fromOffset(math.min(panelWidth, bounds.width), panelHeight)
            background.Position = UDim2.new(1, -bounds.x + cfg.offsetXPx, 1, -bounds.y + cfg.offsetYPx)
        end
        gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
        layout()
    elseif iconOnly then
        background.AnchorPoint = Vector2.new(1, 1)
        background.Size = UDim2.fromOffset(panelWidth, panelHeight)
        background.Position = UDim2.new(1, -22 + cfg.offsetXPx, 0.5, cfg.offsetYPx + rowHeight / 2)
    else
        background.AnchorPoint = Vector2.new(1, 0.5)
        background.Size = UDim2.fromOffset(panelWidth, panelHeight)
        background.Position = UDim2.new(1, -22 + cfg.offsetXPx, 0.5, cfg.offsetYPx)
    end
    if not iconOnly then
        rounded(background, 11)
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(75, 91, 104)
        stroke.Thickness = 1
        stroke.Transparency = 0.12
        stroke.Parent = background
    end
    for index, prompt in ipairs(actions) do
        local y = 6 + (index - 1) * rowHeight
        local action = Instance.new("TextButton")
        action.Name = "InteractionAction_" .. prompt.KeyboardKeyCode.Name
        action.Position = UDim2.fromOffset(6, y)
        action.Size = UDim2.new(1, -12, 0, rowHeight - 6)
        action.BackgroundColor3 = Color3.fromRGB(37, 51, 62)
        if touch then Theme.Apply(action) end
        action.TextColor3 = Color3.fromRGB(244, 246, 249)
        action.Font = Enum.Font.GothamSemibold
        action.TextSize = cfg.fontPx
        action.TextWrapped = true
        action.AutoButtonColor = true
        action.Active = true
        action.RichText = true
        local iconState = prompt:GetAttribute("Game1InteractionIcon")
        if typeof(iconState) == "string" then
            Icons.Apply(action, iconState)
        else
            action.Text = if touch then actionLabel(prompt.ActionText)
                else ("[" .. prompt.KeyboardKeyCode.Name .. "]   " .. actionLabel(prompt.ActionText))
        end
        action.Parent = background
        rounded(action, 8)
        action.Activated:Connect(function()
            if not prompt.Enabled or not prompt:IsDescendantOf(Workspace) then return end
            local root = SpatialRoot.Get(player)
            local selected = if root then nearestCustomPrompt(root) else nil
            if not selected or selected.Parent ~= socket then return end
            if not table.find(availableActions(socket, selected), prompt) then return end
            requestAction(prompt)
        end)
    end
    if layoutIcons then layoutIcons() end
    return gui
end

local function hideSocket(socket: Attachment)
    local gui = visible[socket]
    if gui then gui:Destroy(); visible[socket] = nil end
    visibleSignature[socket] = nil
end

local function renderSocket(socket: Attachment, selected: ProximityPrompt)
    local actions = availableActions(socket, selected)
    if #actions == 0 then hideSocket(socket); return end
    local state = signature(actions)
    if visible[socket] and visibleSignature[socket] == state then return end
    hideSocket(socket)
    visible[socket] = makeGui(socket, actions)
    visibleSignature[socket] = state
end

local function updateCustomPrompt()
    local custom = SpatialRoot.IsCustom(player)
    local root = SpatialRoot.Get(player)
    local alive = not custom or (player.Character and player.Character:GetAttribute("LifeState") == "Alive")
    local nextPrompt = if root and alive and not UiInputGuard.IsWorldSuspended() then nearestCustomPrompt(root) else nil
    if not root or not alive then Registry.Query(nil, "interaction") end
    local anchor = if nextPrompt then nextPrompt.Parent else nil
    local selectedSocket = if anchor and anchor:IsA("Attachment") then anchor :: Attachment else nil
    for socket in pairs(visible) do
        if socket ~= selectedSocket then hideSocket(socket) end
    end
    if selectedSocket and nextPrompt then renderSocket(selectedSocket, nextPrompt) end
end

function Controller.Start()
    if started then return end
    started = true
    Language.Changed:Connect(function()
        for socket in pairs(visible) do hideSocket(socket) end
    end)
    UiSettings.Changed:Connect(function()
        -- Recreate only visible panels; keyboard/gameplay authority is unaffected.
        for socket in pairs(visible) do
            hideSocket(socket)
        end
    end)
    Registry.Start(configurePrompt, removePromptView)
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
        local feedbackRemote = remotes and remotes:WaitForChild("HouseSocketFeedback", 15)
        if not feedbackRemote or not feedbackRemote:IsA("RemoteEvent") then return end
        local gui = Instance.new("ScreenGui")
        gui.Name = "Game1HouseFeedback"
        -- Decorative notification surface. UiInputGuard must not treat its
        -- full-screen transparent host as a world-input blocker (RMB orbit).
        gui:SetAttribute("WorldInputPassthrough", true)
        gui.DisplayOrder = 35
        gui.ResetOnSpawn = false
        gui.Parent = player:WaitForChild("PlayerGui")
        local notification = Instance.new("Frame")
        notification.Name = "NotificationBox"
        notification.AnchorPoint = Vector2.new(0.5, 1)
        notification.BackgroundColor3 = Color3.fromRGB(22, 30, 39)
        notification.BackgroundTransparency = 0.05
        notification.BorderSizePixel = 0
        notification.Visible = false
        notification.Parent = gui
        rounded(notification, 8)
        local message = Instance.new("TextLabel")
        message.Name = "Message"
        message.BackgroundTransparency = 1
        message.TextColor3 = Color3.fromRGB(239, 245, 248)
        message.Font = Enum.Font.GothamMedium
        message.TextWrapped = true
        message.TextXAlignment = Enum.TextXAlignment.Center
        message.Parent = notification
        local revision = 0
        local currentText = ""
        local function applyFeedbackSettings()
            local config = UiSettings.Current().notification
            local padding = tonumber(config.paddingPx) or 5
            local fontPx = tonumber(config.fontPx) or 13
            -- Measure at the configured font so only the content + padding is
            -- painted, not the old permanent 280×42 rectangle.
            local bounds = TextService:GetTextSize(currentText, fontPx, Enum.Font.GothamMedium,
                Vector2.new(430 - 2 * padding, 400))
            notification.Position = UDim2.new(0.5, config.offsetXPx, 0.83, config.offsetYPx)
            notification.Size = UDim2.fromOffset(bounds.X + 2 * padding, bounds.Y + 2 * padding)
            message.Position = UDim2.fromOffset(padding, padding)
            message.Size = UDim2.fromOffset(bounds.X, bounds.Y)
            message.TextSize = fontPx
        end
        applyFeedbackSettings()
        UiSettings.Changed:Connect(applyFeedbackSettings)
        local function showMessage(text: string)
            revision += 1
            local thisRevision = revision
            local floor = string.match(text, "^Лифт · этаж (%d+)$")
            currentText = if floor then Language.Translate("hud.elevator_floor", {floor = floor})
                else Language.FromSource(text)
            message.Text = currentText
            applyFeedbackSettings()
            notification.Visible = true
            task.delay(UiSettings.Current().notification.durationSeconds, function()
                if revision == thisRevision then notification.Visible = false end
            end)
        end
        feedbackRemote.OnClientEvent:Connect(function(payload)
            if typeof(payload) == "string" then
                showMessage(payload)
                return
            end
            if typeof(payload) ~= "table" then return end
            if payload.kind == "toast" and typeof(payload.text) == "string" then
                showMessage(payload.text)
            elseif payload.kind == "resource" and typeof(payload.items) == "table" then
                ResourceFeedback.Show(payload.items)
            end
        end)
    end)
    -- Ten hertz is sufficient for range/visibility UI. The server still
    -- authoritatively validates E/F actions and player life state.
    local elapsed = 0
    RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.HouseSockets", function(dt)
        elapsed += dt
        if elapsed < 0.1 then return end
        elapsed = 0
        updateCustomPrompt()
    end))
    UserInputService.InputBegan:Connect(function(input, processed)
        if processed or UiInputGuard.IsWorldSuspended() or UserInputService:GetFocusedTextBox() then return end
        local key = input.KeyCode.Name
        if key ~= "E" and key ~= "F" then return end
        local root = SpatialRoot.Get(player)
        if not root then return end
        -- Re-evaluate AIM at key press: a stale 10 Hz badge must not activate
        -- an interaction after the camera turns away.
        local selected = nearestCustomPrompt(root)
        if not selected or not selected:IsDescendantOf(Workspace) then return end
        local definition = definitionFor(selected)
        if not definition then return end
        local socket = selected.Parent
        if not socket or not socket:IsA("Attachment") then return end
        local matching: ProximityPrompt? = nil
        for _, name in {"Game1HouseInteraction", "Game1HouseInteractionAlternate"} do
            local prompt = socket:FindFirstChild(name)
            if prompt and prompt:IsA("ProximityPrompt") and prompt.Parent == selected.Parent
                and prompt.Enabled and prompt.KeyboardKeyCode == input.KeyCode then
                matching = prompt; break
            end
        end
        if not matching or not table.find(availableActions(socket, selected), matching) then return end
        requestAction(matching)
    end)
    -- Both keyboard and touch use the same validated custom action path.

end

return table.freeze(Controller)
