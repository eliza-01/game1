-- Published interface_skills_01 sprites map to canonical social animation slots.
local SocialList = {}
local entries = {
    {"bow", "bow", 0, 0}, {"clap", "clap", 128, 0},
    {"confused", "unaware", 256, 0}, {"dance", "dance", 384, 0},
    {"laugh", "laugh", 512, 0}, {"nod_yes", "yes", 640, 0},
    {"shake_no", "no", 0, 128}, {"victory", "victory", 128, 128},
    {"wave", "hi", 256, 128},
}

function SocialList.Create(parent, slotSize, gap, columns)
    local root = Instance.new("Frame")
    root.Name = "SocialList"
    root.Size = UDim2.fromScale(1, 1)
    root.BackgroundTransparency = 1
    root.Visible = false
    root.Parent = parent
    local buttons, rows, strokes, corners, images = {}, {}, {}, {}, {}
    for i, entry in ipairs(entries) do
        local button = Instance.new("ImageButton")
        button.Name = entry[1]
        button.Size = UDim2.fromOffset(slotSize, slotSize)
        button.Position = UDim2.fromOffset(((i-1)%columns)*(slotSize+gap), math.floor((i-1)/columns)*(slotSize+gap))
        button.BackgroundColor3 = Color3.fromRGB(35,47,55)
        button.Image = "rbxassetid://121423610929384"
        button.ImageRectOffset = Vector2.new(entry[3], entry[4])
        button.ImageRectSize = Vector2.new(128, 128)
        local image = Instance.new("ImageLabel")
        image.AnchorPoint = Vector2.new(.5,.5)
        image.Position = UDim2.fromScale(.5,.5)
        image.BackgroundTransparency = 1
        image.Image = button.Image
        image.ImageRectOffset = button.ImageRectOffset
        image.ImageRectSize = button.ImageRectSize
        image.ZIndex = 5
        image.Parent = button
        button.Image = ""
        images[i] = image
        button.ZIndex = 4
        button.Parent = root
        local stroke = Instance.new("UIStroke")
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Color = Color3.fromRGB(100,103,111)
        stroke.Parent = button
        local corner = Instance.new("UICorner")
        corner.Parent = button
        strokes[i], corners[i] = stroke, corner
        buttons[i] = button
        rows[i] = {slug = "social:"..entry[2], socialSlot = entry[2], socialX = entry[3], socialY = entry[4]}
    end
    return {Root = root, Buttons = buttons, Rows = rows, Resize = function(mobile, scale, mobileColumns, iconSize, currentSlotSize)
        local count = if mobile then mobileColumns else columns
        for i, button in ipairs(buttons) do
            local pitch = currentSlotSize+gap+(if mobile then 1/scale else 0)
            button.Size = UDim2.fromOffset(currentSlotSize,currentSlotSize)
            images[i].Size = if mobile then UDim2.fromOffset(iconSize,iconSize) else UDim2.fromScale(1,1)
            button.Position = UDim2.fromOffset(((i-1)%count)*pitch,math.floor((i-1)/count)*pitch)
            strokes[i].Color = if mobile then Color3.fromRGB(221,187,115) else Color3.fromRGB(100,103,111)
            strokes[i].Thickness = if mobile then 1/scale else 1
            corners[i].CornerRadius = UDim.new(0,if mobile then 2/scale else 0)
        end
    end}
end

return table.freeze(SocialList)
