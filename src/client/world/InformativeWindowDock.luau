--!strict
-- Shared bottom information surface. Gameplay presenters supply content, never
-- own a second ScreenGui or write panel/collapse visibility themselves.
-- The same neutral chevron controls are reusable for other informational views.
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local HotbarBounds = require(script.Parent.Parent:WaitForChild("HudHotbarBounds"))
local UiSettings = require(script.Parent:WaitForChild("UiPresentationSettings"))
local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileHudLayout"))

local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local Modal = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcModal"))

local Dock = {}
local singleton: any = nil
local refreshVisibility: (() -> ())? = nil
Modal.OnChanged(function()
    if refreshVisibility then refreshVisibility() end
end)
local HOTBAR_GUTTER = 8
local DEFAULT_TITLE_COLOR = Color3.fromRGB(242, 247, 250)
local DEFAULT_RESTORE_COLOR = Color3.fromRGB(240, 246, 249)
local CHEVRON_COLOR = Color3.fromRGB(225, 235, 242)

type Presentation = {
    titleFont: Enum.Font?,
    titleColor: Color3?,
    showCollapseWhileRouted: boolean?,
    worldActionOnly: boolean?,
}

local function rounded(parent: GuiObject, pixels: number)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, pixels)
    corner.Parent = parent
end

-- Real two-stroke chevrons, not a checkmark or a themed emoji.
local function chevron(button: TextButton, up: boolean, x: number)
    local left = Instance.new("Frame")
    left.Name = "ChevronLeft"
    left.AnchorPoint = Vector2.new(0.5, 0.5)
    left.Position = UDim2.new(0, x, 0.5, 0)
    left.Size = UDim2.fromOffset(10, 2)
    left.Rotation = if up then -42 else 42
    left.BorderSizePixel = 0
    left.BackgroundColor3 = CHEVRON_COLOR
    left.Parent = button

    local right = left:Clone()
    right.Name = "ChevronRight"
    right.Position = UDim2.new(0, x + 7, 0.5, 0)
    right.Rotation = if up then 42 else -42
    right.Parent = button
end

function Dock.Get(): any
    if singleton then return singleton end

    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1InformativeWindow"
    gui.DisplayOrder = 18
    gui.ResetOnSpawn = false
    gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
    gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
    gui.ClipToDeviceSafeArea = true
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
    gui.Parent = playerGui

    local panel = Instance.new("Frame")
    panel.Name = "Panel"
    panel.Visible = false
    panel.AnchorPoint = Vector2.new(0.5, 1)
    panel.Position = UDim2.new(0.5, 0, 1, -24)
    panel.Size = UDim2.new(0.9, 0, 0, 92)
    panel.BackgroundColor3 = Color3.fromRGB(19, 27, 35)
    panel.BackgroundTransparency = 0.04
    panel.BorderSizePixel = 0
    panel.Parent = gui
    rounded(panel, 11)
    local constraint = Instance.new("UISizeConstraint")
    constraint.Name = "SizeLimit"
    constraint.MaxSize = Vector2.new(340, 92)
    constraint.MinSize = Vector2.new(250, 92)
    constraint.Parent = panel
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(89, 106, 120)
    stroke.Transparency = 0.2
    stroke.Parent = panel

    local title = Instance.new("TextLabel")
    title.Name = "SourceTitle"
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(12, 5)
    title.Size = UDim2.new(1, -48, 0, 22)
    title.Font = Enum.Font.GothamSemibold
    title.TextColor3 = DEFAULT_TITLE_COLOR
    title.TextSize = 13
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = panel

    local collapse = Instance.new("TextButton")
    collapse.Name = "Collapse"
    collapse.Position = UDim2.new(1, -34, 0, 5)
    collapse.Size = UDim2.fromOffset(26, 24)
    collapse.BackgroundColor3 = Color3.fromRGB(44, 57, 69)
    collapse.Text = ""
    collapse.AutoButtonColor = true
    collapse.Parent = panel
    rounded(collapse, 6)
    chevron(collapse, false, 9)
    local downLeft = collapse:FindFirstChild("ChevronLeft") :: Frame
    local downRight = collapse:FindFirstChild("ChevronRight") :: Frame
    local content = Instance.new("Frame")
    content.Name = "Contents"
    content.BackgroundTransparency = 1
    content.Position = UDim2.fromOffset(12, 32)
    content.Size = UDim2.new(1, -24, 0, 54)
    content.Parent = panel

    local restore = Instance.new("TextButton")
    restore.Name = "Restore"
    restore.AnchorPoint = Vector2.new(1, 1)
    restore.Size = UDim2.fromOffset(82, 40)
    restore.BackgroundColor3 = Color3.fromRGB(30, 42, 53)
    restore.BackgroundTransparency = 0.05
    restore.TextColor3 = DEFAULT_RESTORE_COLOR
    restore.Text = "Инфо"
    restore.Font = Enum.Font.GothamSemibold
    restore.TextSize = 12
    restore.TextXAlignment = Enum.TextXAlignment.Left
    restore.Visible = false
    restore.AutoButtonColor = true
    restore.Parent = gui
    rounded(restore, 10)
    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 12)
    padding.Parent = restore
    chevron(restore, true, 53)
    local restoreStroke = Instance.new("UIStroke")
    restoreStroke.Color = Color3.fromRGB(104, 122, 139)
    restoreStroke.Transparency = 0.24
    restoreStroke.Parent = restore

    local panes: {[string]: Frame} = {}
    local collapsed: {[Instance]: boolean} = {}
    local currentSource: Instance? = nil
    local currentProvider: string? = nil
    local available = false
    local contentHeight = 54
    local lastWidth = -1
    local lastHeight = -1
    local routedProvider: string? = nil
    local routedSource: Instance? = nil
    local alwaysCollapse = false
    local detailView = false
    local worldActionOnly = false

    local function canInteract(): boolean
        return not worldActionOnly or (not UiInputGuard.IsWorldSuspended() and not Modal.IsOpen())
    end

    local function display()
        local show = available and currentSource ~= nil and canInteract()
        local isCollapsed = show and collapsed[currentSource :: Instance] == true
        local routed = routedSource~=nil and routedSource==currentSource and routedProvider==currentProvider
        panel.Visible = show and not isCollapsed
        collapse.Visible = show and not isCollapsed and (alwaysCollapse or not routed)
        restore.Visible = show and isCollapsed and not routed and not worldActionOnly
    end

    local function canRestore(provider: string, source: Instance): boolean
        return available and provider==currentProvider and source==currentSource and collapsed[source]==true
    end

    local function restoreSource(provider: string, source: Instance): boolean
        if not canRestore(provider,source) then return false end
        collapsed[source] = nil
        display()
        return true
    end

    local function desktopBottom(height: number, panelHeight: number, offset: number): number
        local position,size=HotbarBounds.Get(playerGui)
        if not position or not size then return -24+offset end
        -- Both absolute rectangles and GetInsetArea use CoreUI viewport coordinates,
        -- even when the desktop inventory is outside the CoreUISafeInsets inset.
        local usable=GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
        local top=position.Y-usable.Min.Y
        if top>=height or top+size.Y<=0 then return -24+offset end
        local upper=top-height-HOTBAR_GUTTER
        local desired=math.min(-24,upper)+offset
        -- Positive authored offsets cannot put the panel back over the hotbar.
        -- On extreme tiny views keep the panel reachable even if the gap cannot fit.
        return math.max(math.min(0,panelHeight-height),math.min(desired,upper))
    end

    local function applyStyle()
        local cfg = UiSettings.Current().status
        local headerHeight = math.max(if alwaysCollapse then 48 else 24, cfg.titleFontPx + 8)
        local size = gui.AbsoluteSize
        local width = if size.X >= 240 then size.X else 1280
        local height = if size.Y >= 180 then size.Y else 720
        -- Details scroll inside the same window on short safe areas.
        local bodyHeight = if detailView then math.min(contentHeight, math.max(22, height-headerHeight-28)) else contentHeight
        local panelHeight = headerHeight + 6 + bodyHeight + 6
        panel.Size = UDim2.new(0.9, 0, 0, panelHeight)
        constraint.MaxSize = Vector2.new(340, panelHeight)
        constraint.MinSize = Vector2.new(250, panelHeight)
        title.TextSize = cfg.titleFontPx
        title.Size = UDim2.new(1, if alwaysCollapse then -62 else -48, 0, headerHeight)
        collapse.Size = if alwaysCollapse then UDim2.fromOffset(44,22) else UDim2.fromOffset(26,24)
        -- Retain the hearth button's former centre and right inset.
        collapse.Position = if alwaysCollapse then UDim2.new(1,-50,0,16) else UDim2.new(1,-34,0,5)
        content.Position = UDim2.fromOffset(12, headerHeight + 6)
        content.Size = UDim2.new(1, -24, 0, bodyHeight)

        -- Use the full combat cluster, not only the attack rectangle.
        local bounds = MobileLayout.Resolve(width, height)
        if UiSettings.ActiveDevice() == "mobile" then
            local box = MobileLayout.Context(width, height, panelHeight, math.min(340, width-24))
            local panelWidth, right, bottom = box.width, box.x-cfg.offsetXPx, box.y-cfg.offsetYPx
            if detailView then
                panelWidth = math.max(panelWidth, math.min(240,width-16))
                right = math.clamp(right,8,math.max(8,width-panelWidth-8))
                bottom = math.clamp(bottom,8,math.max(8,height-panelHeight-8))
            end
            panel.AnchorPoint = Vector2.new(1, 1)
            panel.Position = UDim2.new(1, -right, 1, -bottom)
            panel.Size = UDim2.fromOffset(panelWidth, panelHeight)
            constraint.MinSize = Vector2.new(math.min(250, panelWidth), panelHeight)
            local collapsedBox = MobileLayout.Context(width, height, 40, 82)
            restore.Position = UDim2.new(1, -collapsedBox.x + cfg.offsetXPx, 1, -collapsedBox.y + cfg.offsetYPx)
        else
            panel.AnchorPoint = Vector2.new(0.5, 1)
            local xOffset, bottom = cfg.offsetXPx, desktopBottom(height,panelHeight,cfg.offsetYPx)
            if detailView then
                bottom = math.clamp(bottom,math.min(-8,panelHeight-height+8),-8)
                local slack = math.max(0,(width-math.clamp(width*.9,250,340))/2-8)
                xOffset = math.clamp(xOffset,-slack,slack)
            end
            panel.Position = UDim2.new(0.5,xOffset,1,bottom)
            local rightInset = bounds.jump.x + bounds.jump.size + bounds.gap
            restore.Position = UDim2.new(1, -rightInset + cfg.offsetXPx, 1, -bounds.attack.y + cfg.offsetYPx)
        end
        restore.TextSize = math.max(12, cfg.titleFontPx - 1)
    end

    local function refitDesktop()
        if detailView or UiSettings.ActiveDevice()~="mobile" then applyStyle() end
    end

    collapse.Activated:Connect(function()
        if not collapse.Visible or not currentSource or not canInteract() then return end
        collapsed[currentSource] = true
        display()
    end)
    restore.Activated:Connect(function()
        if worldActionOnly or not restore.Visible or not currentProvider or not currentSource then return end
        restoreSource(currentProvider,currentSource)
    end)

    local host = {}

    function host:Pane(provider: string): Frame
        local existing = panes[provider]
        if existing then return existing end
        local pane = Instance.new("Frame")
        pane.Name = provider .. "Contents"
        pane.BackgroundTransparency = 1
        pane.Size = UDim2.fromScale(1, 1)
        pane.Visible = false
        pane.Parent = content
        panes[provider] = pane
        return pane
    end

    function host:Present(provider: string, source: Instance?, caption: string, hasContent: boolean, style: Presentation?)
        if source and hasContent then
            currentSource = source
            currentProvider = provider
            available = true
            worldActionOnly = style~=nil and style.worldActionOnly==true
            title.Text = caption
            title.Font = if style and style.titleFont then style.titleFont else Enum.Font.GothamSemibold
            title.TextColor3 = if style and style.titleColor then style.titleColor else DEFAULT_TITLE_COLOR
            title.TextTruncate = if style then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
            restore.TextColor3 = if style and style.titleColor then style.titleColor else DEFAULT_RESTORE_COLOR
            local showCollapse = style~=nil and style.showCollapseWhileRouted==true
            if showCollapse~=alwaysCollapse then
                alwaysCollapse=showCollapse
                downLeft.Position=if showCollapse then UDim2.new(.5,-1.75,.5,0) else UDim2.new(0,9,.5,0)
                downRight.Position=if showCollapse then UDim2.new(.5,1.75,.5,0) else UDim2.new(0,16,.5,0)
                local armSize=if showCollapse then UDim2.fromOffset(5,1) else UDim2.fromOffset(10,2)
                downLeft.Size,downRight.Size=armSize,armSize
                downLeft.BackgroundColor3=if showCollapse then title.TextColor3 else CHEVRON_COLOR
                downRight.BackgroundColor3=downLeft.BackgroundColor3
                applyStyle()
            end
            for name, pane in pairs(panes) do
                pane.Visible = name == provider
            end
        elseif currentProvider == provider then
            available = false
            currentSource = nil
        end
        display()
    end

    function host:ActiveSource(provider: string): Instance?
        return if available and provider==currentProvider then currentSource else nil
    end

    function host:IsExpanded(provider: string, source: Instance): boolean
        return self:ActiveSource(provider)==source and panel.Visible and canInteract()
    end

    function host:Toggle(provider: string, source: Instance): boolean
        if self:ActiveSource(provider)~=source or not canInteract() then return false end
        collapsed[source] = if collapsed[source] then nil else true
        display()
        return true
    end

    function host:SetToggleRouted(provider: string, source: Instance, enabled: boolean)
        if enabled and self:ActiveSource(provider)==source then
            routedProvider,routedSource=provider,source
        elseif provider==routedProvider and source==routedSource then
            routedProvider,routedSource=nil,nil
        end
        display()
    end

    function host:Forget(source: Instance)
        collapsed[source] = nil
        if routedSource==source then routedProvider,routedSource=nil,nil end
        if currentSource == source then
            available = false
            currentSource = nil
            display()
        end
    end

    function host:Fit(height: number, details: boolean?)
        local bounded = math.clamp(math.ceil(height), 22, 500)
        local size = gui.AbsoluteSize
        local asDetails = details==true
        if asDetails==detailView and bounded == contentHeight and size.X == lastWidth and size.Y == lastHeight then
            return
        end
        detailView = asDetails
        contentHeight = bounded
        lastWidth, lastHeight = size.X, size.Y
        applyStyle()
    end

    refreshVisibility=display
    local visibilityWatches={}
    for _, name in {"Game1CharacterSceneInputBlocked","Game1InventoryInputBlocked","Game1SettingsInputBlocked"} do
        table.insert(visibilityWatches,playerGui:GetAttributeChangedSignal(name):Connect(display))
    end
    local styleWatch=UiSettings.Changed:Connect(applyStyle)
    local positionWatch=gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refitDesktop)
    local insetWatch=GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(refitDesktop)
    local stopHotbarWatch=HotbarBounds.Watch(playerGui,refitDesktop)
    if UiSettings.ActiveDevice()=="mobile" then applyStyle() end
    gui.Destroying:Once(function()
        stopHotbarWatch()
        for _, connection in {styleWatch,positionWatch,insetWatch} do connection:Disconnect() end
        for _, connection in visibilityWatches do connection:Disconnect() end
        refreshVisibility=nil
        singleton=nil
    end)
    -- Layout is applied after the host exists; visibility never depends on
    -- a viewport-resize callback or the first frame's AbsoluteSize being nonzero.
    singleton = host
    return host
end

return table.freeze(Dock)
