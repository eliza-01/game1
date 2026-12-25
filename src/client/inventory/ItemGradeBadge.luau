-- Passive grade lettering; no backing plate, texture or extra input target.
local TextService = game:GetService("TextService")
local Badge = {}
local FONT = Enum.Font.BuilderSansExtraBold
local BOUNDS = Vector2.new(10000, 10000)

function Badge.Create(parent)
    local label = Instance.new("TextLabel")
    label.Name = "GradeBadge"
    label.BorderSizePixel = 0
    label.BackgroundTransparency = 1
    label.Active = false
    label.Selectable = false
    label.Interactable = false
    label.ZIndex = parent.ZIndex + 6
    label.AutoLocalize = false
    label.Font = FONT
    label.TextStrokeColor3 = Color3.new(0, 0, 0)
    label.TextStrokeTransparency = .2
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextYAlignment = Enum.TextYAlignment.Top
    label.TextWrapped = false
    label.Visible = false
    label.Parent = parent

    local previousGrade, previousColor, previousSize, previousScale
    local height, width = 0, 0
    local function layout(grade, color, size, scale)
        if not grade or not color or size < 12 then
            label.Visible = false
            return 0, 0
        end
        label.Visible = true
        label.ZIndex = parent.ZIndex + 6
        -- BuilderSans places its visible capitals below the top of the text box.
        -- The measured capital has 1px left and 4px top clearance from the rim.
        -- Shift right 2px/up 1px to equalize the apparent clearance.
        local leftInset = math.max(1, math.ceil(4 / scale))
        local topInset = math.max(1, math.ceil(1 / scale))
        if grade == previousGrade and color == previousColor and size == previousSize and scale == previousScale then
            return height + topInset, width + leftInset
        end
        previousGrade, previousColor, previousSize, previousScale = grade, color, size, scale
        label.Position = UDim2.fromOffset(leftInset, topInset)
        local fontSize = math.max(1, math.floor(size * .27))
        local maxWidth = math.max(1, math.min(size - leftInset - math.ceil(2 / scale), math.floor(size * .76)))
        local bounds
        repeat
            bounds = TextService:GetTextSize(grade, fontSize, FONT, BOUNDS)
            height = math.max(1, math.ceil(bounds.Y))
            width = math.ceil(bounds.X) + 1
            if width <= maxWidth or fontSize <= 1 then
                label.Size = UDim2.fromOffset(width, height)
                label.TextColor3 = color
                label.Text = grade
                label.TextSize = fontSize
                break
            end
            fontSize -= 1
        until false
        return height + topInset, width + leftInset
    end
    return table.freeze({Layout = layout})
end

return table.freeze(Badge)
