--!strict
-- Fireplace/Campfire information presenter. The shared InformativeWindowDock
-- alone owns open/collapsed visibility; this module only selects a registered
-- source in range and fills its two status rows from server-owned attributes.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local CameraController = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CameraController"))
local UiSettings = require(script.Parent:WaitForChild("UiPresentationSettings"))
local InfoDock = require(script.Parent:WaitForChild("InformativeWindowDock"))
local FireInfoState = require(script.Parent:WaitForChild("FireplaceInfoState"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))

local player = Players.LocalPlayer
local Controller = {}
local started = false
local Registry = require(script.Parent:WaitForChild("SocketSpatialRegistry"))
local FONT = Enum.Font.GothamBold
local GOLD = Color3.fromRGB(255, 227, 155)
local STYLE = table.freeze({titleFont=FONT,titleColor=GOLD,showCollapseWhileRouted=true,worldActionOnly=true})

local function localized(key: string, english: string, russian: string): string
    return if Language.Has(key) then Language.Translate(key)
        elseif Language.Current()=="ru-ru" then russian else english
end

local function rounded(parent: GuiObject, pixels: number)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, pixels)
    corner.Parent = parent
end

local function barRow(parent: Frame, name: string, title: string): Frame
    local entry = Instance.new("Frame")
    entry.Name = name
    entry.BackgroundTransparency = 1
    entry.Size = UDim2.new(1, 0, 0, 25)
    entry.Parent = parent

    local label = Instance.new("TextLabel")
    label.Name = "Label"
    label.BackgroundTransparency = 1
    label.Text = title
    label.Font = FONT
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.TextColor3 = GOLD
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Size = UDim2.fromOffset(65, 22)
    label.Parent = entry

    local bar = Instance.new("Frame")
    bar.Name = "Bar"
    bar.Position = UDim2.fromOffset(68, 3)
    bar.Size = UDim2.new(1, -68, 0, 16)
    bar.BackgroundColor3 = Color3.fromRGB(48, 60, 70)
    bar.ClipsDescendants = true
    bar.Parent = entry
    rounded(bar, 7)

    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.Size = UDim2.fromScale(0, 1)
    fill.BackgroundColor3 = Color3.fromRGB(232, 136, 52)
    fill.Parent = bar
    rounded(fill, 7)

    local remaining = Instance.new("TextLabel")
    remaining.Name = "Remaining"
    remaining.Position = UDim2.fromOffset(1, 0)
    remaining.Size = UDim2.new(1, -2, 1, 0)
    remaining.BackgroundTransparency = 1
    remaining.Font = FONT
    remaining.TextTruncate = Enum.TextTruncate.AtEnd
    remaining.TextColor3 = Color3.fromRGB(249, 249, 249)
    remaining.TextSize = 11
    remaining.Parent = bar

    local outline = Instance.new("UIStroke")
    outline.Name = "CaptionOutline"
    outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
    outline.Color = Color3.fromRGB(0, 0, 0)
    outline.Thickness = 1
    outline.Transparency = 0
    outline.Parent = remaining
    return entry
end

local function setBar(entry: Frame, ratio: number, caption: string, color: Color3)
    entry.Bar.Fill.Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1)
    entry.Bar.Fill.BackgroundColor3 = color
    entry.Bar.Remaining.Text = caption
end

function Controller.Start()
    if started then return end
    started = true
    local dock = InfoDock.Get()
    local pane = dock:Pane("fireplace")
    local fuelRow = barRow(pane, "FuelRow", "Огонь")
    local cookRow = barRow(pane, "CookRow", "Блюдо")
    local rowHeight = 25
    local fuelDetails: any = nil
    local fuelTrigger = Instance.new("TextButton")
    fuelTrigger.Name = "FuelOptions"
    fuelTrigger.Text = ""
    fuelTrigger.AutoButtonColor = false
    fuelTrigger.BackgroundTransparency = 1
    fuelTrigger.Size = UDim2.fromScale(1,1)
    fuelTrigger.Parent = fuelRow

    local function canUseFuel(source: Attachment): boolean
        if not source:IsDescendantOf(Workspace) or not dock:IsExpanded("fireplace",source)
            or not FireInfoState.HasContent(source) then return false end
        local character = player.Character
        local root = SpatialRoot.Get(player)
        local record = Registry.Get(source)
        local life = character and character:GetAttribute("LifeState")
        return character~=nil and (life==nil or life=="Alive") and root~=nil and record~=nil and Registry.Use(record,root.Position)
    end

    local function applyStyle()
        local cfg = UiSettings.Current().status
        local barHeight = math.max(16, cfg.timerFontPx + 6)
        rowHeight = math.max(25, cfg.labelFontPx + 6, barHeight + 4)
        for index, entry in ipairs({fuelRow, cookRow}) do
            entry.Position = UDim2.fromOffset(0, (index - 1) * (rowHeight + 2))
            entry.Size = UDim2.new(1, 0, 0, rowHeight)
            entry.Label.TextSize = cfg.labelFontPx
            entry.Label.Size = UDim2.fromOffset(65, rowHeight)
            entry.Bar.Position = UDim2.fromOffset(68, math.floor((rowHeight - barHeight) / 2))
            entry.Bar.Size = UDim2.new(1, -68, 0, barHeight)
            entry.Bar.Remaining.TextSize = cfg.timerFontPx
        end
    end
    applyStyle()
    UiSettings.Changed:Connect(applyStyle)

    local function render(socket: Attachment, timeNow: number, dt: number)
        dock:Present("fireplace", socket,
            if socket.Name == "fire_socket" then Language.Translate("hud.campfire")
                else Language.Translate("action.fireplace"), true, STYLE)
        if fuelDetails and fuelDetails.Step(socket,dt,timeNow) then
            fuelRow.Visible=false
            cookRow.Visible=false
            dock:Fit(fuelDetails.Height,true)
            return
        end

        local fuel = tostring(socket:GetAttribute("Game1FireplaceFuelState") or "empty")
        local fuelEnd = tonumber(socket:GetAttribute("Game1FireplaceFuelEndsAt")) or 0
        local fuelDuration = tonumber(socket:GetAttribute("Game1FireplaceFuelDuration")) or 0
        local potPresent = socket:GetAttribute("Game1FireplacePotPresent") == true
        local queueTotal = tonumber(socket:GetAttribute("Game1FireplaceQueueTotalSeconds")) or 0
        local queueRemaining = tonumber(socket:GetAttribute("Game1FireplaceQueueRemainingSeconds")) or 0
        local queueSyncedAt = tonumber(socket:GetAttribute("Game1FireplaceQueueSyncedAt")) or timeNow
        local queueActive = socket:GetAttribute("Game1FireplaceQueueActive") == true
        -- Snapshot time is a moving timer only while the server is actively
        -- cooking a portion; the rest of the queue holds through cold/embers.
        if queueActive then queueRemaining = math.max(0, queueRemaining - math.max(0, timeNow - queueSyncedAt)) end

        -- A pot may remain after the fuel runs out.
        if fuel == "firewood" or fuel == "fire" or fuel == "embers" then
            local remaining = math.max(0, fuelEnd - timeNow)
            setBar(fuelRow, if fuelDuration > 0 then remaining / fuelDuration else 0,
                (if fuel == "embers" then (Language.Translate("hud.embers") .. " · ") else (Language.Translate("hud.fire") .. " · "))
                    .. tostring(math.ceil(remaining)) .. Language.Translate("hud.seconds"),
                if fuel == "embers" then Color3.fromRGB(192, 76, 67) else Color3.fromRGB(235, 145, 55))
        else
            setBar(fuelRow, 0, Language.Translate("hud.not_burning"), Color3.fromRGB(105, 116, 126))
        end
        fuelRow.Visible = true

        cookRow.Visible = potPresent or queueTotal > 0
        if queueTotal > 0 then
            local time = tostring(math.ceil(queueRemaining))..Language.Translate("hud.seconds")
            local caption = if queueActive then time
                elseif queueRemaining>0 then localized("cooking.paused_short","Paused","На паузе").." · "..time
                else Language.Translate("feedback.ready")
            setBar(cookRow, 1-queueRemaining/queueTotal, caption, Color3.fromRGB(92, 171, 116))
        elseif potPresent then
            setBar(cookRow, 0, Language.Translate("hud.empty_pot"), Color3.fromRGB(105, 116, 126))
        end

        local contentHeight = rowHeight + (if cookRow.Visible then rowHeight + 2 else 0)
        dock:Fit(contentHeight)
    end

    fuelTrigger.Activated:Connect(function()
        local source = dock:ActiveSource("fireplace")
        if not fuelRow.Visible or not source or not source:IsA("Attachment") or not canUseFuel(source) then return end
        if not fuelDetails then
            fuelDetails=require(script.Parent:WaitForChild("FireplaceFuelPanel")).Create(pane,canUseFuel)
        end
        if fuelDetails.Open(source) then render(source,Workspace:GetServerTimeNow(),0) end
    end)

    local previous: {[Attachment]: boolean} = {}
    local elapsed = 0
    RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.FireplaceHUD", function(dt)
        elapsed += dt
        if elapsed < 0.1 then return end
        local dtElapsed=elapsed
        elapsed = 0
        local root = SpatialRoot.Get(player)
        local closest: Attachment? = nil
        local firstHit = math.huge
        local candidates = Registry.Query(root and root.Position, "fireplace")
        local camera = Workspace.CurrentCamera
        local ray: Ray? = nil
        if camera and root and #candidates > 0 then
            local cursor = CameraController.CursorPoint()
            local viewport = camera.ViewportSize
            ray = camera:ViewportPointToRay(viewport.X * cursor.X, viewport.Y * cursor.Y)
        end
        local current: {[Attachment]: boolean} = {}
        for _, record in ipairs(candidates) do
            local socket = record.socket
            if not root or not Registry.Use(record,root.Position) or not FireInfoState.HasContent(socket) then continue end
            current[socket] = true
            local hit = ray and Registry.Aim(record,ray.Origin,ray.Direction)
            if hit and hit < firstHit then firstHit,closest=hit,socket end
        end
        -- Only previously local sources can have collapsed UI state. Clear
        -- their state on range exit or stream-out without scanning the world.
        for socket in pairs(previous) do
            if not current[socket] then dock:Forget(socket) end
        end
        previous = current
        if closest then
            render(closest, Workspace:GetServerTimeNow(), dtElapsed)
        else
            if fuelDetails then fuelDetails.Close() end
            dock:Present("fireplace", nil, "", false)
        end
    end))
end

return table.freeze(Controller)
