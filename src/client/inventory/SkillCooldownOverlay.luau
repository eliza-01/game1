-- A remaining-time mask for one square skill icon, created on demand.
local Overlay = {}
local DIM = Color3.fromRGB(4, 8, 15)
local EDGE = NumberSequence.new({
    NumberSequenceKeypoint.new(0, 1),
    NumberSequenceKeypoint.new(.498, 1),
    NumberSequenceKeypoint.new(.502, .28),
    NumberSequenceKeypoint.new(1, .28),
})

local function noninteractive(class, name, z)
    local object = Instance.new(class)
    object.Name = name
    object.ZIndex = z
    object.BackgroundTransparency = 1
    object.BorderSizePixel = 0
    object.Active = false
    object.Interactable = false
    object.Selectable = false
    return object
end

function Overlay.Create(button)
    local maskZ = button.ZIndex + 3
    local root = noninteractive("Frame", "SkillCooldown", maskZ)
    root.AnchorPoint = Vector2.new(.5, .5)
    root.Position = UDim2.fromScale(.5, .5)
    root.Visible = false
    root.Parent = button

    local function half(name, right)
        local clip = noninteractive("Frame", name, maskZ)
        clip.Position = UDim2.fromScale(if right then .5 else 0, 0)
        clip.Size = UDim2.fromScale(.5, 1)
        clip.ClipsDescendants = true
        clip.Parent = root

        -- Each child covers the whole icon; clip to its side so the shared
        -- midpoint remains the rotation origin on both sides.
        local fill = noninteractive("Frame", "Dim", maskZ)
        fill.Position = UDim2.fromScale(if right then -1 else 0, 0)
        fill.Size = UDim2.fromScale(2, 1)
        fill.BackgroundColor3 = DIM
        fill.BackgroundTransparency = 0
        fill.Parent = clip
        local edge = Instance.new("UIGradient")
        edge.Transparency = EDGE
        edge.Parent = fill
        return clip, edge
    end

    local right, rightEdge = half("RightHalf", true)
    local _, leftEdge = half("LeftHalf", false)
    local text = noninteractive("TextLabel", "RemainingSeconds", maskZ + 1)
    text.Size = UDim2.fromScale(1, .72)
    text.Position = UDim2.fromScale(0, .14)
    text.AutoLocalize = false
    text.TextScaled = true
    text.Font = Enum.Font.BuilderSansExtraBold
    text.TextColor3 = Color3.fromRGB(255, 255, 255)
    text.TextStrokeColor3 = Color3.fromRGB(3, 5, 10)
    text.TextStrokeTransparency = .12
    text.Parent = root
    local bounds = Instance.new("UITextSizeConstraint")
    bounds.MaxTextSize = 23
    bounds.Parent = text

    local lastSize, lastAngle, lastLabel
    return table.freeze({
        Resize=function(size)
            if lastSize == size then return end
            lastSize = size
            root.Size = UDim2.fromOffset(size, size)
        end,
        Draw=function(remaining, duration)
            if remaining <= 0 or duration <= 0 then root.Visible = false; return end
            local angle = 360 * (1 - math.clamp(remaining / duration, 0, 1))
            if angle ~= lastAngle then
                lastAngle = angle
                -- 0 reveals nothing; 90 reveals the top-right quadrant;
                -- 180 reveals the whole right half; 270 also reveals bottom-left.
                right.Visible = angle < 180
                rightEdge.Rotation = math.min(angle, 180)
                leftEdge.Rotation = math.max(angle, 180)
            end
            local seconds = math.ceil(remaining)
            if seconds ~= lastLabel then
                lastLabel = seconds
                text.Text = if seconds < 60 then tostring(seconds) else string.format("%d:%02d", math.floor(seconds/60), seconds%60)
            end
            root.Visible = true
        end,
    })
end

return table.freeze(Overlay)
