--!strict
-- One input-transparent, screen-centred receipt, above all in-game windows.
local TextService = game:GetService("TextService")
local client = script.Parent.Parent
local Icons = require(client:WaitForChild("HudIcons"))
local Language = require(client:WaitForChild("localization"):WaitForChild("LanguageState"))
local View = {}

local SHOW_SECONDS = 0.95
local MAX_WAITING = 12
local DISPLAY_ORDER = 1000
local FONT = Enum.Font.GothamBold
local CAPTIONS = table.freeze({
    ["ru-ru"] = "Получено", ["en-us"] = "Received", ["de-de"] = "Erhalten",
    ["zh-cn"] = "已获得", ["it-it"] = "Ricevuto", ["es-es"] = "Recibido",
    ["fr-fr"] = "Reçu", ["pt-br"] = "Recebido", ["ja-jp"] = "獲得", ["ko-kr"] = "획득",
})
type Receipt = {key: string, icon: string, amount: number}

local function label(name: string, parent: Instance, color: Color3): TextLabel
    local text = Instance.new("TextLabel")
    text.Name = name
    text.BackgroundTransparency = 1
    text.Active = false
    text.Selectable = false
    text.AutoLocalize = false
    text:SetAttribute("Game1ManualLocale", true)
    text.Font = FONT
    text.TextColor3 = color
    text.Parent = parent
    return text
end

function View.Create(playerGui: PlayerGui)
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1RewardReceipt"
    gui.DisplayOrder = DISPLAY_ORDER
    gui.ResetOnSpawn = false
    gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
    gui.Enabled = false
    gui:SetAttribute("WorldInputPassthrough", true)
    gui.Parent = playerGui

    local box = Instance.new("Frame")
    box.Name = "Receipt"
    box.AnchorPoint = Vector2.new(.5, .5)
    box.Position = UDim2.fromScale(.5, .5)
    box.Active = false
    box.Selectable = false
    box.BackgroundColor3 = Color3.fromRGB(21, 29, 38)
    box.BackgroundTransparency = 0.12
    box.BorderSizePixel = 0
    box.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 9)
    corner.Parent = box

    local caption = label("Received", box, Color3.fromRGB(242, 246, 249))
    local amount = label("Quantity", box, Color3.fromRGB(169, 240, 199))
    local icon = Instance.new("Frame")
    icon.Name = "RewardIcon"
    icon.BackgroundTransparency = 1
    icon.Active = false
    icon.Selectable = false
    icon.Parent = box

    local active: Receipt? = nil
    local waiting: {Receipt} = {}
    local queued: {[string]: Receipt} = {}
    local mounted: string? = nil
    local generation = 0

    local function layout()
        local entry = active
        if not entry then return end
        local maxWidth = math.max(100, gui.AbsoluteSize.X - 24)
        local fontSize, size, gap, pad, height = 20, 32, 8, 14, 48
        if maxWidth < 320 then fontSize, size, gap, pad, height = 17, 26, 6, 10, 42 end
        caption.Text = CAPTIONS[Language.Current()] or CAPTIONS["en-us"]
        amount.Text = "x" .. string.format("%.0f", entry.amount)
        local function measure(text: string): number
            return math.ceil(TextService:GetTextSize(text, fontSize, FONT, Vector2.new(10000, height)).X)
        end
        local countWidth = math.min(measure(amount.Text) + 2, math.floor(maxWidth * 0.49))
        local labelWidth = math.min(measure(caption.Text) + 2, math.max(8, maxWidth - countWidth - pad*2 - gap*2 - size))
        box.Size = UDim2.fromOffset(pad*2 + labelWidth + gap*2 + size + countWidth, height)
        caption.Position = UDim2.fromOffset(pad, 0)
        caption.Size = UDim2.fromOffset(labelWidth, height)
        caption.TextScaled = true
        icon.Position = UDim2.fromOffset(pad + labelWidth + gap, (height-size)/2)
        icon.Size = UDim2.fromOffset(size, size)
        amount.Position = UDim2.fromOffset(pad + labelWidth + gap*2 + size, 0)
        amount.Size = UDim2.fromOffset(countWidth, height)
        amount.TextScaled = true
        if mounted ~= entry.icon then
            mounted = entry.icon
            Icons.Mount(icon, entry.icon)
        end
    end

    local function advance()
        active = table.remove(waiting, 1)
        local entry = active
        gui.Enabled = entry ~= nil
        if not entry then return end
        queued[entry.key] = nil
        layout()
        local tick = generation
        task.delay(SHOW_SECONDS, function()
            if generation == tick and gui.Parent then advance() end
        end)
    end

    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local locale = Language.Changed:Connect(layout)
    gui.Destroying:Once(function() locale:Disconnect() end)
    return {
        Push = function(key: string, iconKey: string, count: number)
            local current = active
            if current and current.key == key then
                current.amount += count
                layout()
                return
            end
            local pending = queued[key]
            if pending then pending.amount += count; return end
            if #waiting >= MAX_WAITING then
                local stale = table.remove(waiting, 1)
                if stale then queued[stale.key] = nil end
            end
            local value: Receipt = {key = key, icon = if Icons.Has(iconKey) then iconKey else "InventoryToggle", amount = count}
            table.insert(waiting, value)
            queued[key] = value
            if not active then advance() end
        end,
        Clear = function()
            generation += 1
            active = nil
            table.clear(waiting)
            table.clear(queued)
            gui.Enabled = false
        end,
    }
end

return table.freeze(View)
