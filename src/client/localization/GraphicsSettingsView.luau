-- Presentation only; shared GraphicsState owns the current session preference.
local Language = require(script.Parent:WaitForChild("LanguageState"))
local Graphics = require(script.Parent:WaitForChild("GraphicsState"))
local View = {}
View.__index = View
local function rounded(obj)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,7)
    corner.Parent = obj
end
local function label(parent, name, y)
    local obj = Instance.new("TextLabel")
    obj.Name = name
    obj.Size = UDim2.new(1,0,0,30)
    obj.Position = UDim2.fromOffset(0,y)
    obj.BackgroundTransparency = 1
    obj.TextColor3 = Color3.fromRGB(211,222,227)
    obj.Font = Enum.Font.GothamBold
    obj.TextSize = 14
    obj.TextXAlignment = Enum.TextXAlignment.Left
    obj.Parent = parent
    return obj
end
function View.new(panel)
    local frame = Instance.new("ScrollingFrame")
    frame.Name = "GraphicsSettings"
    frame.BackgroundTransparency = 1
    frame.BorderSizePixel = 0
    frame.ScrollBarThickness = 3
    frame.ScrollingDirection = Enum.ScrollingDirection.Y
    frame.CanvasSize = UDim2.fromOffset(0,92)
    frame.Visible = false
    frame.Parent = panel
    local vfx = label(frame,"Vfx",0)
    local shadows = label(frame,"ShadowsStub",48)
    shadows.TextColor3 = Color3.fromRGB(135,148,160)
    local buttons = {}
    for i, quality in ipairs({"Low","High"}) do
        local item = Instance.new("TextButton")
        item.Name = quality
        item.Size = UDim2.new(0.26,-5,0,34)
        item.Position = UDim2.new(0.48+(i-1)*0.26,0,0,0)
        item.TextColor3 = Color3.fromRGB(240,238,222)
        item.Font = Enum.Font.GothamBold
        item.TextSize = 13
        item.TextWrapped = true
        item.Parent = frame
        rounded(item)
        item.Activated:Connect(function() Graphics.SetVfx(quality) end)
        buttons[quality] = item
    end
    vfx.Size = UDim2.new(0.46,0,0,34)
    local function paint()
        vfx.Text = Language.Translate("settings.vfx")
        shadows.Text = Language.Translate("settings.shadows_stub")
        for quality, button in pairs(buttons) do
            button.Text = Language.Translate("settings.vfx_" .. string.lower(quality))
            button.BackgroundColor3 = if Graphics.Vfx() == quality then Color3.fromRGB(70,114,100) else Color3.fromRGB(44,59,71)
        end
    end
    Graphics.Changed:Connect(paint)
    Language.Changed:Connect(paint)
    paint()
    return setmetatable({frame=frame},View)
end
function View:SetVisible(value) self.frame.Visible = value end
function View:Resize(top, available)
    self.frame.Position = UDim2.fromOffset(18,top)
    self.frame.Size = UDim2.new(1,-36,0,available)
end
return View
