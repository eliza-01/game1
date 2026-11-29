-- Shared icon art; debug-only tooltip and tint adapter.
local HudIcons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Icons = {}
local labels = {
    TL = "Test Loadout",
    CS = "Custom scaling",
    HS = "House sockets",
    CD = "Camera",
    HP = "Health UI",
    UI = "UI presentation",
    GP = "Gameplay test",
    AG = "Aggro radius",
    LD = "LOD diagnostics",
    AP = "Appearance debug",
}
function Icons.Mount(id: string, launcher: TextButton): (Color3) -> ()
    local paint = HudIcons.Apply(launcher, id, nil, .7)
    local tip = Instance.new("TextLabel")
    tip.Name = "DebugTooltip"
    tip.Text = assert(labels[id])
    tip.Font = Enum.Font.GothamMedium
    tip.TextSize = 12
    tip.TextColor3 = Color3.fromRGB(239, 244, 248)
    tip.BackgroundColor3 = Color3.fromRGB(22, 28, 36)
    tip.BorderSizePixel = 0
    tip.Size = UDim2.fromOffset(146, 25)
    tip.Position = UDim2.fromOffset(0, -28)
    tip.Visible = false
    tip.Active = false
    tip.ZIndex = launcher.ZIndex + 4
    tip:SetAttribute("WorldInputPassthrough", true)
    tip.Parent = launcher
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = tip
    launcher.MouseEnter:Connect(function()
        local screen = launcher:FindFirstAncestorWhichIsA("ScreenGui")
        if screen then
            local x = math.min(0, screen.AbsoluteSize.X - launcher.AbsolutePosition.X - 146 - 8)
            local y = if launcher.AbsolutePosition.Y >= 28 then -28 else 47
            tip.Position = UDim2.fromOffset(x, y)
        end
        tip.Visible = true
    end)
    launcher.MouseLeave:Connect(function() tip.Visible = false end)
    return paint
end
return table.freeze(Icons)
