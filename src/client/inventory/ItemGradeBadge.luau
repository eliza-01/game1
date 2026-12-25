-- Native, passive clipped-label geometry. No textures, per-frame work or extra input targets.
local TextService = game:GetService("TextService")
local Badge = {}
local FONT = Enum.Font.BuilderSansExtraBold
local BOUNDS = Vector2.new(10000, 10000)
local EDGE = NumberSequence.new({
    NumberSequenceKeypoint.new(0, 0),
    NumberSequenceKeypoint.new(.495, 0),
    NumberSequenceKeypoint.new(.505, 1),
    NumberSequenceKeypoint.new(1, 1),
})

local function passive(parent, class, name, z)
    local object = Instance.new(class)
    object.Name = name
    object.BorderSizePixel = 0
    object.Active = false
    object.Selectable = false
    object.Interactable = false
    object.ZIndex = z
    object.Parent = parent
    return object
end

function Badge.Create(parent)
    local root = passive(parent, "Frame", "GradeBadge", parent.ZIndex + 6)
    root.BackgroundTransparency = 1
    root.Visible = false
    local body = passive(root, "Frame", "Body", root.ZIndex)
    local edge = passive(root, "Frame", "SlantedEdge", root.ZIndex)
    local gradient = Instance.new("UIGradient")
    gradient.Rotation = 45
    gradient.Transparency = EDGE
    gradient.Parent = edge
    local label = passive(root, "TextLabel", "Grade", root.ZIndex + 1)
    label.AutoLocalize = false
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(20, 17, 24)
    label.Font = FONT
    label.TextXAlignment = Enum.TextXAlignment.Center
    label.TextYAlignment = Enum.TextYAlignment.Center
    label.TextWrapped = false
    local previousGrade, previousColor, previousSize, previousScale
    local height, width = 0, 0
    local function layout(grade, color, size, scale)
        if not grade or not color or size < 12 then
            root.Visible = false
            return 0, 0
        end
        root.Visible = true
        root.ZIndex = parent.ZIndex + 6
        body.ZIndex, edge.ZIndex, label.ZIndex = root.ZIndex, root.ZIndex, root.ZIndex + 1
        if grade == previousGrade and color == previousColor and size == previousSize and scale == previousScale then
            return height, width
        end
        previousGrade, previousColor, previousSize, previousScale = grade, color, size, scale
        local padding = math.max(1, math.ceil(1 / scale))
        local fontSize = math.max(1, math.floor(size * .22))
        local maxWidth = math.floor(size * .83)
        local bounds
        repeat
            bounds = TextService:GetTextSize(grade, fontSize, FONT, BOUNDS)
            height = math.max(1, math.ceil(bounds.Y) + padding)
            local cut = math.max(1, math.ceil(height * .55))
            local bodyWidth = math.ceil(bounds.X) + 2 * padding
            width = bodyWidth + cut
            if width <= maxWidth or fontSize <= 1 then
                root.Size = UDim2.fromOffset(width, height)
                body.Size = UDim2.fromOffset(bodyWidth, height)
                body.BackgroundColor3, edge.BackgroundColor3 = color, color
                edge.Position = UDim2.fromOffset(bodyWidth, 0)
                edge.Size = UDim2.fromOffset(cut, height)
                label.Size = UDim2.fromOffset(bodyWidth, height)
                label.Text = grade
                label.TextSize = fontSize
                break
            end
            fontSize -= 1
        until false
        return height, width
    end
    return table.freeze({Layout = layout})
end

return table.freeze(Badge)
