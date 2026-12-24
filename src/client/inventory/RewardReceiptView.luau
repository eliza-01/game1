--!strict
-- One confirmed receipt stream: announcements and small bag toasts.
local TextService = game:GetService("TextService")
local client = script.Parent.Parent
local Icons = require(client:WaitForChild("HudIcons"))
local ProgressionToast = require(client:WaitForChild("combat"):WaitForChild("ProgressionToastView"))
local Language = require(client:WaitForChild("localization"):WaitForChild("LanguageState"))
local View = {}

local SHOW_SECONDS = 2.95
local EXTRA_TOP_GAP = 2
local DISPLAY_ORDER = 1100 -- Mobile inventory reaches 1000.
local FONT = Enum.Font.GothamBold
local INK = Color3.fromRGB(242, 246, 249)
local GAIN = Color3.fromRGB(169, 240, 199)
local SPEND = Color3.fromRGB(255, 160, 143)
type Receipt = {key: string, icon: string, amount: number, missingLabel: string?, nameColor: Color3?, notice: (() -> string)?}

local function passive(object: GuiObject)
    object.Active = false
    object.Interactable = false
    object.Selectable = false
end

local function label(name: string, parent: Instance, color: Color3): TextLabel
    local text = Instance.new("TextLabel")
    text.Name = name
    text.BackgroundTransparency = 1
    passive(text)
    text.AutoLocalize = false
    text:SetAttribute("Game1ManualLocale", true)
    text.Font = FONT
    text.TextScaled = false
    text.TextWrapped = false
    text.TextTruncate = Enum.TextTruncate.AtEnd
    text.TextColor3 = color
    text.Parent = parent
    return text
end

local function frame(name: string, parent: Instance): Frame
    local value = Instance.new("Frame")
    value.Name = name
    value.BackgroundTransparency = 1
    value.BorderSizePixel = 0
    passive(value)
    value.Parent = parent
    return value
end

local function mergeKey(receipt: Receipt): string
    return receipt.key .. (if receipt.amount<0 then ":spent" else ":gain")
end

local function queue(gui: ScreenGui, maxWaiting: number, render: (Receipt?) -> ())
    local active: Receipt? = nil
    local waiting: {Receipt} = {}
    local queued: {[string]: Receipt} = {}
    local generation = 0
    local function advance()
        active = table.remove(waiting, 1)
        local entry = active
        render(entry)
        if not entry then return end
        if not entry.notice then queued[mergeKey(entry)] = nil end
        local tick = generation
        task.delay(SHOW_SECONDS, function()
            if generation == tick and gui.Parent then advance() end
        end)
    end
    return {
        Push = function(value: Receipt)
            local current = active
            if not value.notice and current and mergeKey(current) == mergeKey(value) then
                current.amount += value.amount
                render(current)
                return
            end
            local pending = if value.notice then nil else queued[mergeKey(value)]
            if pending then pending.amount += value.amount; return end
            if #waiting >= maxWaiting then
                local stale = table.remove(waiting, 1)
                if stale and not stale.notice then queued[mergeKey(stale)] = nil end
            end
            table.insert(waiting, value)
            if not value.notice then queued[mergeKey(value)] = value end
            if not active then advance() end
        end,
        Clear = function()
            generation += 1
            active = nil
            table.clear(waiting)
            table.clear(queued)
            render(nil)
        end,
    }
end

local function measure(value: string, fontSize: number, height: number): number
    return math.ceil(TextService:GetTextSize(value, fontSize, FONT, Vector2.new(10000, height)).X)
end

local function fitLine(text: TextLabel, preferred: number, width: number, height: number)
    local fontSize=preferred
    while fontSize>10 and measure(text.Text,fontSize,height)>width do fontSize-=1 end
    text.TextSize=fontSize
end

local function itemName(entry: Receipt): string
    local slug=entry.key:match("^item:(.+)$") or entry.key:match("^currency:(.+)$")
    local localeKey=if slug then "items."..slug else ""
    return if slug and Language.Has(localeKey) then Language.Translate(localeKey) else (entry.missingLabel or "")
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

    local box = frame("Receipt", gui)
    box.AnchorPoint = Vector2.new(.5, 0)
    box.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    box.BackgroundTransparency = 0
    box.Visible = false
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 9)
    corner.Parent = box
    local amount = label("Quantity", box, GAIN)
    local nameLabel = label("ItemName", box, INK)
    nameLabel.Visible = false
    local icon = frame("RewardIcon", box)

    local compact = frame("InventoryReceipt", gui)
    compact.Visible = false
    local smallIcon = frame("AcquiredIcon", compact)
    local smallAmount = label("AcquiredQuantity", compact, GAIN)
    local smallName = label("AcquiredName", compact, INK)
    smallName.Visible = false
    smallName.TextStrokeTransparency = .45
    smallAmount.TextStrokeTransparency = .45
    smallAmount.TextSize = 14

    local largeEntry: Receipt? = nil
    local smallEntry: Receipt? = nil
    local mountedLarge: string? = nil
    local mountedSmall: string? = nil

    local function positionLarge()
        if not largeEntry then
            ProgressionToast.SetReceiptHeight(0)
            return
        end
        local size,origin = gui.AbsoluteSize,gui.AbsolutePosition
        local x,y = size.X/2,math.max(8,8-origin.Y)+EXTRA_TOP_GAP -- Progression HUD disabled or not mounted yet.
        local occupied = 0
        local anchor = ProgressionToast.Anchor()
        if anchor then
            local absolute,bounds=anchor.AbsolutePosition,anchor.AbsoluteSize
            local half=box.Size.X.Offset/2
            local minX=math.min(size.X/2,8+half)
            x=math.clamp(absolute.X-origin.X+bounds.X/2,minX,size.X-minX)
            local target=absolute.Y-origin.Y+bounds.Y+ProgressionToast.TopGapPx
            y=math.max(0,target+EXTRA_TOP_GAP)
            occupied=box.Size.Y.Offset+y-target
        end
        box.Position=UDim2.fromOffset(x,y)
        ProgressionToast.SetReceiptHeight(occupied)
    end

    local function layoutLarge()
        local entry = largeEntry
        if not entry then positionLarge();return end
        local maxWidth = math.max(100, gui.AbsoluteSize.X - 24)
        local fontSize, size, gap, pad, height = 20, 32, 8, 14, 48
        if maxWidth < 320 then fontSize, size, gap, pad, height = 17, 26, 6, 10, 42 end
        local notice = entry.notice
        amount.Visible = notice == nil
        amount.Text = if notice then "" else (if entry.amount<0 then "-" else "+") .. string.format("%.0f",math.abs(entry.amount))
        amount.TextColor3=if entry.amount<0 then SPEND else GAIN
        local showName = notice ~= nil or (entry.missingLabel ~= nil and entry.missingLabel ~= "")
        nameLabel.Visible = showName
        nameLabel.Text = if notice then notice() elseif showName then itemName(entry) else ""
        nameLabel.TextColor3 = entry.nameColor or INK
        if entry.icon == "" then size=0 end
        icon.Visible=size>0
        local countWidth=if notice then 0 else math.min(measure(amount.Text,fontSize,height)+2,math.floor(maxWidth*.33))
        local iconGap=if size>0 then gap else 0
        local nameGap=if showName and not notice then gap else 0
        local nameWidth=if showName then math.min(measure(nameLabel.Text,fontSize,height)+2,
            math.max(1,maxWidth-pad*2-countWidth-iconGap-size-nameGap)) else 0
        box.Size=UDim2.fromOffset(pad*2+countWidth+iconGap+size+nameGap+nameWidth,height)
        amount.Position=UDim2.fromOffset(pad,0)
        amount.Size=UDim2.fromOffset(countWidth,height)
        fitLine(amount,fontSize,countWidth,height)
        icon.Position=UDim2.fromOffset(pad+countWidth+iconGap,(height-size)/2)
        icon.Size=UDim2.fromOffset(size,size)
        if showName then
            nameLabel.Position=UDim2.fromOffset(pad+countWidth+iconGap+size+nameGap,0)
            nameLabel.Size=UDim2.fromOffset(nameWidth,height)
            fitLine(nameLabel,fontSize,nameWidth,height)
        end
        if size>0 and mountedLarge ~= entry.icon then
            mountedLarge = entry.icon
            Icons.Mount(icon, entry.icon)
        end
        positionLarge()
    end

    local bag: ScreenGui? = nil
    local toggle: GuiObject? = nil
    local menuToggle: GuiObject? = nil
    local journal: GuiObject? = nil
    local function layoutSmall()
        local entry = smallEntry
        if not entry then return end
        local size = gui.AbsoluteSize
        local compactIconSize = if entry.icon ~= "" then 16 else 0
        local glyphWidth, height = if compactIconSize > 0 then 20 else 0, 20
        local count = "x" .. string.format("%.0f", entry.amount)
        local showName = compactIconSize == 0 and entry.missingLabel ~= nil
        smallName.Visible = showName
        smallName.Text = if showName then itemName(entry) else ""
        smallName.TextColor3 = entry.nameColor or INK
        smallAmount.Text = count
        local measured = measure(count,14,height)+2
        local maxWidth=math.max(1,math.min(180,size.X-16))
        local gap=if showName then 4 else 0
        local nameWidth=if showName then math.max(1,math.min(measure(smallName.Text,14,height)+2,maxWidth-measured-gap)) else 0
        local width=math.min(glyphWidth+nameWidth+gap+measured,maxWidth)
        local available=math.max(1,width-glyphWidth-nameWidth-gap)
        if showName then
            smallName.Position=UDim2.fromOffset(glyphWidth,0)
            smallName.Size=UDim2.fromOffset(nameWidth,height)
            fitLine(smallName,14,nameWidth,height)
        end
        smallAmount.Position=UDim2.fromOffset(glyphWidth+nameWidth+gap,0)
        smallAmount.Size=UDim2.fromOffset(available,height)
        fitLine(smallAmount,14,available,height)
        smallIcon.Size = UDim2.fromOffset(compactIconSize,compactIconSize)
        smallIcon.Position = UDim2.fromOffset(0,2)
        smallIcon.Visible = compactIconSize > 0
        if compactIconSize > 0 and mountedSmall ~= entry.icon then
            mountedSmall = entry.icon
            Icons.Mount(smallIcon,entry.icon)
        end
        compact.Size = UDim2.fromOffset(width,height)
        local x,y = size.X-width-16,size.Y-height-67 -- Bag unavailable during startup/respawn.
        local anchor=if menuToggle and menuToggle.Visible then menuToggle else toggle
        if bag and bag.Enabled and anchor and anchor.Visible and anchor.AbsoluteSize.X > 0 then
            local abs, origin = anchor.AbsolutePosition, gui.AbsolutePosition
            x = abs.X-origin.X+(anchor.AbsoluteSize.X-width)/2
            y = abs.Y-origin.Y-height-5
            if y < 8 then y = abs.Y-origin.Y+anchor.AbsoluteSize.Y+5 end
            if anchor==toggle and journal and journal.Visible then
                local left=abs.X-origin.X-width-6
                if left>=8 then
                    x,y=left,abs.Y-origin.Y+(anchor.AbsoluteSize.Y-height)/2
                else
                    y=journal.AbsolutePosition.Y-origin.Y-height-5
                end
            end
        end
        compact.Position = UDim2.fromOffset(math.clamp(x,8,math.max(8,size.X-width-8)),
            math.clamp(y,8,math.max(8,size.Y-height-8)))
    end

    local bagLinks: {RBXScriptConnection} = {}
    local toggleLinks: {RBXScriptConnection} = {}
    local function release(links: {RBXScriptConnection})
        for _, connection in ipairs(links) do connection:Disconnect() end
        table.clear(links)
    end
    local function findToggle()
        release(toggleLinks)
        local candidate = if bag then bag:FindFirstChild("InventoryToggle") else nil
        toggle = if candidate and candidate:IsA("GuiObject") then candidate else nil
        local menuCandidate=if bag then bag:FindFirstChild("MobileMenuToggle") else nil
        menuToggle=if menuCandidate and menuCandidate:IsA("GuiObject") then menuCandidate else nil
        local questCandidate = if bag then bag:FindFirstChild("QuestToggle") else nil
        journal = if questCandidate and questCandidate:IsA("GuiObject") then questCandidate else nil
        local function watchAnchor(widget: GuiObject?)
            if not widget then return end
            for _, property in ipairs({"AbsolutePosition", "AbsoluteSize", "Visible"}) do
                table.insert(toggleLinks,widget:GetPropertyChangedSignal(property):Connect(layoutSmall))
            end
        end
        watchAnchor(toggle)
        watchAnchor(menuToggle)
        watchAnchor(journal)
        layoutSmall()
    end
    local function findBag()
        release(bagLinks)
        local candidate = playerGui:FindFirstChild("Game1DevInventory")
        bag = if candidate and candidate:IsA("ScreenGui") then candidate else nil
        if bag then
            table.insert(bagLinks,bag:GetPropertyChangedSignal("Enabled"):Connect(layoutSmall))
            local function toggleChanged(child: Instance)
                if child.Name == "InventoryToggle" or child.Name == "QuestToggle" or child.Name == "MobileMenuToggle" then findToggle() end
            end
            table.insert(bagLinks,bag.ChildAdded:Connect(toggleChanged))
            table.insert(bagLinks,bag.ChildRemoved:Connect(toggleChanged))
        end
        findToggle()
    end
    local function bagChanged(child: Instance)
        if child.Name == "Game1DevInventory" then findBag() end
    end
    local added, removed = playerGui.ChildAdded:Connect(bagChanged), playerGui.ChildRemoved:Connect(bagChanged)
    findBag()
    local function layout()
        layoutLarge()
        layoutSmall()
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
        positionLarge()
        layoutSmall()
    end)
    local anchorLink = ProgressionToast.WatchAnchor(positionLarge)
    local locale = Language.Changed:Connect(layout)
    gui.Destroying:Once(function()
        added:Disconnect()
        removed:Disconnect()
        locale:Disconnect()
        anchorLink:Disconnect()
        ProgressionToast.SetReceiptHeight(0)
        release(bagLinks)
        release(toggleLinks)
    end)
    local function visibility()
        box.Visible,compact.Visible=largeEntry~=nil,smallEntry~=nil
        gui.Enabled=box.Visible or compact.Visible
    end
    local announced = queue(gui, 12, function(entry)
        largeEntry=entry
        visibility()
        layoutLarge()
    end)
    local acquired = queue(gui, 6, function(entry)
        smallEntry=entry
        visibility()
        layoutSmall()
    end)
    return {
        Push = function(key: string, iconKey: string, count: number, large: boolean, missingLabel: string?, nameColor: Color3?)
            local route = if large then announced else acquired
            route.Push({key=key, icon=if Icons.Has(iconKey) then iconKey else "", amount=count, missingLabel=missingLabel, nameColor=nameColor})
        end,
        Notice = function(key: string, resolve: () -> string)
            announced.Push({key=key, icon="", amount=0, notice=resolve})
        end,
        Clear = function()
            announced.Clear()
            acquired.Clear()
        end,
    }
end

return table.freeze(View)
