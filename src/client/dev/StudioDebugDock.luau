-- Shared authorized Studio / Published debug toolbar coordinates. ScreenGui keeps the Roblox Core UI inset.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Input = game:GetService("UserInputService")
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local HudCornerLayout = require(script.Parent.Parent:WaitForChild("HudCornerLayout"))
local SettingsLauncher = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("SettingsLauncherView"))
local UiInputMode = require(script.Parent.Parent:WaitForChild("UiInputMode"))
local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Profile = require(script.Parent:WaitForChild("DebugDockProfile"))
local StudioDebugDock = {}
local Icons = require(script.Parent:WaitForChild("StudioDebugIcons"))

local BUTTON_SIZE = 44
local BUTTON_GAP = 8
local TOP = 8 + BUTTON_SIZE -- reserve one launcher height for Roblox Performance Stats
local WINDOW_TOP = TOP + BUTTON_SIZE + BUTTON_GAP
local function profile()
    return Profile.Resolve(Input.TouchEnabled, Access.GameplayTestEnabled())
end
local STEP = BUTTON_SIZE + BUTTON_GAP
local CLOSED = Color3.fromRGB(28, 37, 48)
local SELECTED = Color3.fromRGB(31, 76, 70)
local TEXT = Color3.fromRGB(239, 244, 248)
local ACCENT = Color3.fromRGB(72, 214, 180)
local EXPANDED = "Game1DebugDockExpanded"
local OPEN = "Game1DebugPanelOpen"
local started = false
local function availableWidth(): number
    local camera = Workspace.CurrentCamera
    return if camera then camera.ViewportSize.X else 0
end
local function debugLeft(width: number, height: number?): number
    local camera=Workspace.CurrentCamera
    local _,left=SettingsLauncher.Resolve(width,height or (camera and camera.ViewportSize.Y) or width)
    return left
end

local function columns(width: number, height: number?, slotCount: number): number
    if width <= 0 then return slotCount end
    local right = 8
    if Input.TouchEnabled then
        local camera = Workspace.CurrentCamera
        local weapon = MobileLayout.Resolve(width, height or (camera and camera.ViewportSize.Y) or width).weapon
        right = math.max(right, weapon.margin + 2*weapon.size + weapon.gap + BUTTON_GAP)
    end
    return HudCornerLayout.DebugColumns(width, right, BUTTON_SIZE, BUTTON_GAP, slotCount,debugLeft(width,height))
end

function StudioDebugDock.ButtonPosition(id: string, width: number?, height: number?): UDim2
    local active = profile()
    local slot = assert(active.slots[id], "inactive debug panel: " .. id) + 1
    local viewport=width or availableWidth()
    local count = columns(viewport, height, active.count + 1)
    return UDim2.fromOffset(debugLeft(viewport,height) + (slot % count) * STEP, TOP + math.floor(slot / count) * STEP)
end

function StudioDebugDock.WindowPosition(id: string, width: number, viewportWidth: number?, viewportHeight: number?): UDim2
    local viewport = viewportWidth or availableWidth()
    local desiredX = StudioDebugDock.ButtonPosition(id, viewport, viewportHeight).X.Offset
    local x = if viewport > 0 then math.min(desiredX, math.max(8, viewport - width - 8)) else desiredX
    return UDim2.fromOffset(x, WINDOW_TOP + (math.ceil((profile().count + 1) / columns(viewport, viewportHeight, profile().count + 1)) - 1) * STEP)
end

function StudioDebugDock.Start()
    if started or not Access.ClientAllowed() then return end
    started = true
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
    playerGui:SetAttribute(EXPANDED, false)
    playerGui:SetAttribute(OPEN, "")
    local gui=Instance.new("ScreenGui")
    gui.Name="Game1DebugDockGui"
    gui.ResetOnSpawn=false
    gui.DisplayOrder=135
    local request=Instance.new("BindableEvent")
    request.Name="ToggleRequested"
    request.Parent=gui
    gui.Parent=playerGui
    local master=Instance.new("TextButton")
    master.Name="DebugDockToggle"
    master.Size=UDim2.fromOffset(BUTTON_SIZE,BUTTON_SIZE)
    local function layout()
        master.Position=UDim2.fromOffset(debugLeft(gui.AbsoluteSize.X,gui.AbsoluteSize.Y),TOP)
        master.Visible=not UiInputMode.IsTouchLayout() or playerGui:GetAttribute("Game1MobileNavigationAvailable")~=true
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local layoutMode=UiInputMode.WatchLayout(layout)
    local adjacentLayout=SettingsLauncher.WatchGeometry(layout)
    local navMode=playerGui:GetAttributeChangedSignal("Game1MobileNavigationAvailable"):Connect(layout)
    gui.Destroying:Once(function() layoutMode:Disconnect();adjacentLayout:Disconnect();navMode:Disconnect() end)
    layout()
    master.TextColor3=TEXT
    master.Font=Enum.Font.GothamBold
    master.TextSize=13
    master.BorderSizePixel=0
    master.AutoButtonColor=false
    master.Parent=gui
    local corner=Instance.new("UICorner")
    corner.CornerRadius=UDim.new(0,8)
    corner.Parent=master
    if Input.TouchEnabled then Theme.Apply(master) end
    local function paint()
        local expanded=playerGui:GetAttribute(EXPANDED)==true
        master.Text=if expanded then "DBG −" else "DBG +"
        master.BackgroundColor3=if expanded then SELECTED else CLOSED
    end
    local function toggle()
        local expanded=playerGui:GetAttribute(EXPANDED)~=true
        if not expanded then playerGui:SetAttribute(OPEN, "") end
        playerGui:SetAttribute(EXPANDED,expanded)
    end
    master.Activated:Connect(toggle)
    request.Event:Connect(toggle)
    playerGui:GetAttributeChangedSignal(EXPANDED):Connect(paint)
    paint()
end

-- Each launcher reflects its actual panel, never hover or initial construction.
-- ScreenGui size includes its inset; all slots reflow together when it changes.
function StudioDebugDock.Bind(id: string, launcher: TextButton, panel: GuiObject, width: number, adaptive: boolean?, bottomHeight: number?)
    local screen = launcher:FindFirstAncestorWhichIsA("ScreenGui") :: ScreenGui
    screen.DisplayOrder = 135 -- Above the game HUD, below character creation and language selection.
    launcher.Name = "DebugLauncher" .. id
    launcher.AutoButtonColor = false
    local paintIcon = Icons.Mount(id, launcher)
    local playerGui = screen.Parent
    local function visibility()
        local expanded=playerGui:GetAttribute(EXPANDED)==true
        launcher.Visible=expanded
        if not expanded then panel.Visible=false end
    end
    playerGui:GetAttributeChangedSignal(EXPANDED):Connect(visibility)
    visibility()
    local function layout()
        local viewport = screen.AbsoluteSize.X
        launcher.Position = StudioDebugDock.ButtonPosition(id, viewport, screen.AbsoluteSize.Y)
        local panelWidth = if adaptive then math.min(width, math.max(1, viewport - 16)) else width
        local position = StudioDebugDock.WindowPosition(id, panelWidth, viewport, screen.AbsoluteSize.Y)
        if bottomHeight then
            -- Bottom-left panels keep their bottom edge fixed as the viewport changes.
            panel.AnchorPoint = Vector2.new(0, 1)
            panel.Position = UDim2.new(0, 8, 1, -8)
            panel.Size = UDim2.fromOffset(panelWidth, math.max(1, math.min(bottomHeight, screen.AbsoluteSize.Y - position.Y.Offset - 16)))
        else
            panel.Position = position
        end
        if adaptive and not bottomHeight then
            panel.Size = UDim2.fromOffset(panelWidth, math.max(1, math.min(585, screen.AbsoluteSize.Y - position.Y.Offset - 8)))
        end
    end
    local function paint()
        local open = panel.Visible and screen.Enabled
        if Input.TouchEnabled then Theme.Apply(launcher)
        else launcher.BackgroundColor3 = if open then SELECTED else CLOSED end
        paintIcon(if open then ACCENT else TEXT)
    end
    screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local layoutMode=UiInputMode.WatchLayout(layout)
    local adjacentLayout=SettingsLauncher.WatchGeometry(layout)
    launcher.Destroying:Once(function() layoutMode:Disconnect();adjacentLayout:Disconnect() end)
    screen:GetPropertyChangedSignal("Enabled"):Connect(paint)
    panel:GetPropertyChangedSignal("Visible"):Connect(paint)
    layout(); paint()
end

StudioDebugDock.ButtonSize = BUTTON_SIZE
return StudioDebugDock
