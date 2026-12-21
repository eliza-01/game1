local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local KeyList = {}
local ROW_HEIGHT = 54
local ICON_PADDING = 2
local ICON_SIZE = ROW_HEIGHT - 2 * ICON_PADDING
local LABEL_LEFT = 64

function KeyList.Create(parent, surface)
    local list = Instance.new("ScrollingFrame")
    list.Name = "Keys"
    list.Size = UDim2.fromScale(1,1)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 4
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.fromOffset(0,0)
    list.Visible = false
    list.ZIndex = parent.ZIndex
    list.Parent = parent
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0,8)
    layout.Parent = list

    local function label(parentRow,name,value,y,size,color)
        local item = Instance.new("TextLabel")
        item.Name = name
        item:SetAttribute("Game1ManualLocale",true)
        item.AutoLocalize = false
        item.Text = value
        item.TextSize = size
        item.Font = Enum.Font.GothamMedium
        item.TextColor3 = color
        item.TextXAlignment = Enum.TextXAlignment.Left
        item.TextTruncate = Enum.TextTruncate.AtEnd
        item.BackgroundTransparency = 1
        item.Position = UDim2.fromOffset(LABEL_LEFT,y)
        item.Size = UDim2.new(1,-LABEL_LEFT-12,0,20)
        item.ZIndex = parentRow.ZIndex + 1
        item.Parent = parentRow
    end
    return {
        SetVisible = function(visible) list.Visible = visible end,
        Render = function(rows)
            for _, row in list:GetChildren() do if row ~= layout then row:Destroy() end end
            for i, data in ipairs(rows) do
                local row = Instance.new("Frame")
                row.Name = "Key_"..i
                row.LayoutOrder = i
                row.Size = UDim2.new(1,-8,0,ROW_HEIGHT)
                row.BorderSizePixel = 0
                row.BackgroundColor3 = surface.Fill
                row.BackgroundTransparency = surface.Transparency
                row.ZIndex = parent.ZIndex + 1
                row.Parent = list
                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(0,7)
                corner.Parent = row
                local icon = Instance.new("Frame")
                icon.Position = UDim2.fromOffset(6,ICON_PADDING)
                icon.Size = UDim2.fromOffset(ICON_SIZE,ICON_SIZE)
                icon.BackgroundTransparency = 1
                icon.ZIndex = row.ZIndex+1
                icon.Parent = row
                Icons.Mount(icon,if data.kind == "door" then "HouseKey" else "ChestKey",nil,1)
                local plot = if type(data.plotIndex) == "number"
                    then Language.Translate("creation.plot_number",{number=string.format("%02d",data.plotIndex)}) else "—"
                local kind = if data.kind == "door" then "hud.inventory_door_key" else "hud.inventory_chest_key"
                label(row,"KeyType",Language.Translate(kind),6,14,Color3.fromRGB(239,234,223))
                label(row,"KeyOwnerAndPlot", data.ownerName.."  ·  "..plot,28,12,Color3.fromRGB(158,174,183))
            end
        end,
    }
end

return table.freeze(KeyList)
