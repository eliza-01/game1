--!strict
-- Five fixed playtest category slots; the existing picker owns all equipment requests.
local GuiService = game:GetService("GuiService")
local Layout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))
local ActionRegistry = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileActionRegistry"))
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Bounds = require(script.Parent:WaitForChild("MobileWeaponSlotBounds"))
local Slots = {}
local TYPES = {"dagger", "sword", "bigsword", "bow", "axe"}
function Slots.Create(gui: ScreenGui, choose: (string) -> ())
    local buttons: {[string]: TextButton} = {}
    for _, kind in ipairs(TYPES) do
        local button = Instance.new("TextButton")
        button.Name = "WeaponSlot_" .. kind
        button.AnchorPoint = Vector2.new(1, 0)
        button.Text = ""
        button.BorderSizePixel = 0
        Theme.Apply(button)
        local outline = Instance.new("UIStroke")
        outline.Color = Color3.fromRGB(255, 218, 116)
        outline.Thickness = 2
        outline.Transparency = 1
        outline.Parent = button
        button.Parent = gui
        local corner = Instance.new("UICorner")
        -- Keep the selected outline round, matching the badge art.
        corner.CornerRadius = UDim.new(0.5, 0)
        corner.Parent = button
        if kind == "axe" and not Icons.Has(kind) then
            button.Text = "Axe" -- no fabricated atlas rectangle
            button.TextScaled = true
            button.TextColor3 = Color3.new(1,1,1)
        else
            Icons.Apply(button, kind)
        end
        ActionRegistry.Register(button, "Weapon", function() choose(kind) end)
        buttons[kind] = button
    end
    local result = {}
    function result.Layout()
        -- Anchor in DeviceSafeInsets but measure using the combat HUD's
        -- CoreUISafeInsets rectangle; the common layout owns the slot scale.
        local area = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
        local size = area.Max - area.Min
        local box = Layout.Resolve(size.X, size.Y).weapon
        for i, kind in ipairs(TYPES) do
            local button = buttons[kind]
            button.Size = UDim2.fromOffset(box.size, box.size)
            local column = if i == 5 then 2 else (i-1)%2
            local line = if i == 5 then 0 else math.floor((i-1)/2)
            button.Position = UDim2.new(1,-box.margin-column*(box.size+box.gap),0,
                box.margin+line*(box.size+box.gap))
        end
    end
    function result.SetSelected(kind: any)
        for key, button in pairs(buttons) do
            local outline = button:FindFirstChildOfClass("UIStroke")
            if outline then outline.Transparency = if key == kind then 0 else 1 end
        end
    end
    function result.SetVisible(visible: boolean)
        for _, button in pairs(buttons) do button.Visible = visible end
    end
    local insetConnection = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(result.Layout)
    gui.Destroying:Once(function() insetConnection:Disconnect() end)
    result.Layout()
    Bounds.Observe(gui,buttons)
    return result
end
return table.freeze(Slots)
