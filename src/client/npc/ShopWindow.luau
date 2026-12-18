--!strict
-- Multisell renders the server-authored offer and submits only the selected offer key.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Router = require(script.Parent:WaitForChild("InteractionWindowRouter"))
local Ui = require(script.Parent:WaitForChild("ShopUi"))
local Detail = require(script.Parent:WaitForChild("ShopDetail"))
local QuestFocus = require(script.Parent:WaitForChild("ShopQuestFocus"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local ItemCatalog = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))

local Modal = require(script.Parent:WaitForChild("NpcModal"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local Window = {}
local purchaseRemote: RemoteFunction?
local statusText = {
    bought = {"Purchased", "Куплено"},
    owned_items_locked = {"Unequip the item you want to pay with", "Снимите предмет, которым хотите расплатиться"},
    unpublished_offer = {"An item is unavailable", "Предмет не зарегистрирован или снят с обращения"},
    unsupported_offer = {"This offer is not supported by this inventory", "Этот обмен недоступен для текущего инвентаря"},
    ownership_read_only = {"This inventory is read-only", "Инвентарь доступен только для просмотра"},
    insufficient_items = {"Not enough ingredients", "Не хватает ингредиентов"},
    inventory_full = {"Inventory is full", "Инвентарь заполнен"},
    item_retired = {"An item is no longer available", "Один из предметов недоступен"},
    unknown_item = {"An item is unavailable", "Предмет не зарегистрирован или снят с обращения"},
    shop_expired = {"Speak to the NPC again", "Поговори с NPC ещё раз"},
    shop_stale = {"Offer changed. Try again.", "Предложение изменилось. Повтори попытку."},
    economy_busy = {"Wait a moment", "Подожди немного"},
    economy_unavailable = {"Not confirmed. Retry the same offer.", "Не подтверждено. Повтори тот же обмен."},
    retry_same_offer = {"Retry the previous offer first", "Сначала повтори предыдущий обмен"},
    inventory_refresh_required = {"Check your inventory before retrying", "Проверь инвентарь перед новой попыткой"},
    persistent_profile_required = {"A saved character is required", "Нужен сохранённый персонаж"},
    invalid_offer = {"Offer is unavailable", "Предложение недоступно"},
}
local NAME = "Game1BlacksmithWindow"
local GAP = 8
local DETAIL_INSET = 10
local FOOTER_GAP = 6
local BUY_HEIGHT = 44
local STATUS_HEIGHT = 36
local en = {
    exchange = "Item exchange", section = "Section", items = "Items",
    empty = "There are no offers in this section.", noSections = "There are no sections yet.",
    required = "Give", noIngredients = "No items listed.", unknown = "Unknown item",
}
local ru = {
    exchange = "Обмен предметов", section = "Раздел", items = "Товары",
    empty = "В этом разделе пока нет товаров.", noSections = "Разделов пока нет.",
    required = "Отдать", noIngredients = "Состав не указан.", unknown = "Неизвестный предмет",
}

local TILE_ICON_SIZE = 57
local TILE_TOP = 7
local TILE_LABEL_Y = TILE_TOP + TILE_ICON_SIZE + 10 + 5
local TILE_LABEL_HEIGHT = 52
local SECTION_HEIGHT = TILE_LABEL_Y + TILE_LABEL_HEIGHT + 4

local function makeSectionGrid(scroll: ScrollingFrame): Frame
    return Ui.frame(scroll, "Grid")
end

-- Lay out each row around its own center, including a partial final row.
local function fitSections(grid: Frame, buttons: {TextButton}, available: number, availableHeight: number)
    local width = math.max(1, available - 2 * Ui.ScrollGutter)
    local columns = math.clamp(math.floor((width + GAP) / (112 + GAP)), 1, 5)
    local tileWidth = math.min(144, math.floor((width - (columns - 1) * GAP) / columns))
    local pitch = tileWidth + GAP
    local count = #buttons
    for index, button in ipairs(buttons) do
        local row = math.floor((index - 1) / columns)
        local column = (index - 1) % columns
        local rowCount = math.min(columns, count - row * columns)
        button.Size = UDim2.fromOffset(tileWidth, SECTION_HEIGHT)
        button.Position = UDim2.new(.5, (column - (rowCount - 1) / 2) * pitch, 0, row * (SECTION_HEIGHT + GAP))
    end
    local rowsHeight = math.max(0, math.ceil(count / columns) * (SECTION_HEIGHT + GAP) - GAP)
    local freeHeight = availableHeight - 2 * Ui.SectionVerticalGutter - rowsHeight
    grid.Position = UDim2.fromOffset(0, math.max(0, math.floor(freeHeight * .5)))
    grid.Size = UDim2.new(1, 0, 0, rowsHeight)
end

local function sectionTile(parent: Frame, index: number, name: string, iconKey: string): (TextButton, TextLabel)
    local button = Ui.button(parent, "Tile", "")
    button.LayoutOrder = index
    button.AnchorPoint = Vector2.new(.5, 0)
    local icon = Ui.framedIcon(button, iconKey, TILE_ICON_SIZE)
    icon.AnchorPoint = Vector2.new(.5, 0)
    icon.Position = UDim2.new(.5, 0, 0, TILE_TOP)
    local label = Ui.text(button, name, 14, Ui.Ink, true)
    label.Name = "Caption"
    label.TextXAlignment = Enum.TextXAlignment.Center
    label.TextYAlignment = Enum.TextYAlignment.Top
    label.Position = UDim2.fromOffset(5, TILE_LABEL_Y)
    label.Size = UDim2.new(1, -10, 0, TILE_LABEL_HEIGHT)
    label.TextWrapped = true
    return button, label
end

local function makeOfferGrid(scroll: ScrollingFrame): (Frame, UIGridLayout)
    local container = Ui.frame(scroll, "Grid")
    container.Size = UDim2.new(1, 0, 0, 0)
    local layout = Instance.new("UIGridLayout")
    layout.CellPadding = UDim2.fromOffset(GAP, GAP)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = container
    layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        container.Size = UDim2.new(1, 0, 0, layout.AbsoluteContentSize.Y)
    end)
    return container, layout
end

local function fitOfferGrid(grid: UIGridLayout, available: number, minWidth: number, height: number, cap: number)
    local width = math.max(1, math.floor(available) - 6)
    local columns = math.clamp(math.floor((width + GAP) / (minWidth + GAP)), 1, cap)
    grid.FillDirectionMaxCells = columns
    grid.CellSize = UDim2.fromOffset(math.max(1, math.floor((width - (columns - 1) * GAP) / columns)), height)
end

local function offerTile(parent: Frame, index: number, name: string, iconKey: string, count: string): (TextButton, UIStroke, TextLabel)
    local button = Ui.button(parent, "Tile", "")
    button.LayoutOrder = index
    local icon = Ui.itemIcon(button, iconKey, 38)
    icon.AnchorPoint = Vector2.new(.5, 0)
    icon.Position = UDim2.new(.5, 0, 0, 7)
    local label = Ui.text(button, name, 12, Ui.ProductName, true)
    label.Name = "ProductName"
    label.TextXAlignment = Enum.TextXAlignment.Center
    label.Position = UDim2.fromOffset(5, 49)
    label.Size = UDim2.new(1, -10, 0, 33)
    label.TextWrapped = true
    local units = Ui.text(button, count, 11, Ui.BrightGold)
    units.Name = "Quantity"
    units.Position = UDim2.fromOffset(5, 82)
    units.Size = UDim2.new(1, -10, 0, 16)
    units.TextXAlignment = Enum.TextXAlignment.Center
    return button, Ui.border(button), label
end

local function open(playerGui: Instance, data: any)
    local strings = if Language.Current() == "ru-ru" then ru else en
    local function itemInfo(slug: string): (string, string?)
        local item = ItemCatalog.GetBySlug(slug)
        local key = "items." .. slug
        local name = if Language.Has(key) then Language.Translate(key)
            elseif item and type(item.name) == "string" and item.name ~= "" then item.name
            elseif slug ~= "" then slug else strings.unknown
        return name, if item and type(item.description) == "string" then item.description else nil
    end

    local function offerName(recipe)
        local default = itemInfo(tostring((recipe.product or {}).slug or ""))
        return Text.Phrase(recipe.titleKey, if type(recipe.title) == "string" and recipe.title ~= "" then recipe.title else default)
    end
    local gui = Instance.new("ScreenGui")
    gui.Name = NAME
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 95
    gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
    Modal.Show(gui)
    gui.Parent=playerGui
    local guide = QuestFocus.Create(gui,data.questGuide,Ui.Accent)

    local viewport = Ui.frame(gui, "SafeViewport")
    viewport.Size = UDim2.fromScale(1, 1)
    local card = Ui.frame(viewport, "ShopCard", Ui.Background)
    card.AnchorPoint = Vector2.new(.5, .5)
    card.Position = UDim2.fromScale(.5, .5)
    card.ClipsDescendants = true
    Ui.border(card)
    local header = Ui.frame(card, "Header", Ui.Surface)
    header.Size = UDim2.new(1, 0, 0, 48)
    local close = Ui.button(header, "Close", "×")
    close.Size = UDim2.fromOffset(44, 44)
    close.Position = UDim2.new(1, -46, 0, 2)
    close.TextSize = 21
    close.Activated:Connect(function() gui:Destroy() end)
    local back = Ui.button(header, "Back", "‹")
    back.Size = UDim2.fromOffset(44, 44)
    back.Position = UDim2.fromOffset(2, 2)
    back.TextSize = 24
    local title = Ui.text(header, "", 18, Ui.Ink, true)
    title.Name = "ShopTitle"
    local body = Ui.frame(card, "Body")
    body.Position = UDim2.fromOffset(10, 58)
    body.Size = UDim2.new(1, -20, 1, -68)

    local sections = Ui.scroll(body, "MultisellSections", true)
    sections.Size = UDim2.fromScale(1, 1)
    local sectionTiles = makeSectionGrid(sections)
    local offers = Ui.scroll(body, "MultisellRecipes")
    local offerTiles, offerGrid = makeOfferGrid(offers)
    local detailFrame = Ui.frame(body, "SelectedRecipe", Ui.Surface)
    detailFrame.ClipsDescendants=true
    local detail = Ui.scroll(detailFrame, "Details")
    detail.Position = UDim2.fromOffset(DETAIL_INSET,DETAIL_INSET)
    detail.ClipsDescendants=true
    local footer=Ui.frame(detailFrame,"CheckoutFooter")
    footer.AnchorPoint=Vector2.new(0,1)
    footer.Position=UDim2.new(0,DETAIL_INSET,1,-DETAIL_INSET)
    local buy=Ui.button(footer,"Buy","")
    buy.Size=UDim2.new(1,0,0,BUY_HEIGHT)
    buy.TextWrapped=true
    local radius=Instance.new("UICorner")
    radius.CornerRadius=UDim.new(0,5)
    radius.Parent=buy
    local padding=Instance.new("UIPadding")
    padding.PaddingLeft=UDim.new(0,3)
    padding.PaddingRight=UDim.new(0,3)
    padding.PaddingTop=UDim.new(0,3)
    padding.PaddingBottom=UDim.new(0,3)
    padding.Parent=buy
    local status=Ui.text(footer,"",12,Ui.Muted)
    status.Position=UDim2.fromOffset(0,BUY_HEIGHT+FOOTER_GAP)
    status.Size=UDim2.new(1,0,0,STATUS_HEIGHT)
    status.TextWrapped=true
    local footerSize=-1
    local function fitCheckout(hasOffer,hasStatus)
        local height=if hasOffer then BUY_HEIGHT+(if hasStatus then FOOTER_GAP+STATUS_HEIGHT else 0) else 0
        if height==footerSize then return end
        footerSize=height
        footer.Size=UDim2.new(1,-2*DETAIL_INSET,0,height)
        footer.Visible=hasOffer
        -- The last ingredient can scroll to the edge of a clipped viewport
        -- which ends before the separate checkout footer on every layout.
        local reserved=2*DETAIL_INSET+height+(if hasOffer then FOOTER_GAP else 0)
        detail.Size=UDim2.new(1,-2*DETAIL_INSET,1,-reserved)
    end
    local busy = false
    local nextSeq = data.nextSeq
    local expired = false
    local notices = {}
    local alive = true
    local empty = Ui.text(body, "", 14, Ui.Muted)
    empty.Size = UDim2.new(1, 0, 0, 40)
    empty.TextXAlignment = Enum.TextXAlignment.Center

    local pages = data.pages or {}
    local activePage: any = nil
    local selected: any = nil
    local rendered: any = nil
    local selectedTile: TextButton? = nil
    local selectedStroke: UIStroke? = nil
    local showProduct = false
    local wide = false
    local itemLabels: {[TextLabel]: any} = {}
    local sectionLabels: {[TextLabel]: any} = {}
    local offerButtons: {[TextButton]: any} = {}
    local sectionTilesOrder: {TextButton} = {}

    local function refreshGuide(detailsOnly: boolean)
        if not guide then return end
        local active=guide.HasTargets()
        for button, recipe in pairs(offerButtons) do
            guide.Style(button, if not active or not offers.Visible then "normal"
                elseif guide.IsGoal(recipe) then "focus" else "dim", Ui.BrightGold)
        end
        local target=guide.IsGoal(selected)
        guide.Style(buy, if not active or not buy.Visible or not detailFrame.Visible then "normal"
            elseif target then "focus" else "dim")
        -- On a section without a remaining goal, or mobile details after a
        -- successful purchase, Back is the visible route to the next offer.
        guide.Style(back, if active and back.Visible and (not guide.PageHasGoal(activePage)
            or (detailsOnly and not target)) then "focus" else "normal")
        guide.Refresh()
    end

    local function sectionName(page)
        return Text.Phrase(page.titleKey, tostring(page.title or page.id or strings.section))
    end

    local function refresh()
        local hasPage = activePage ~= nil
        local detailsOnly = hasPage and not wide and showProduct and selected ~= nil
        local isEmpty = if hasPage then #(activePage.recipes or {}) == 0 else #pages == 0
        sections.Visible = not hasPage and not isEmpty
        offers.Visible = hasPage and not isEmpty and not detailsOnly
        detailFrame.Visible = hasPage and not isEmpty and (wide or detailsOnly)
        if detailFrame.Visible and rendered ~= selected then
            Detail.render(detail, selected, strings, itemInfo, offerName)
            rendered = selected
        end
        local russian = Language.Current() == "ru-ru"
        local problem = if selected then selected.unavailable or (if expired then "shop_expired" else notices[selected]) else nil
        local enabled = selected ~= nil and not selected.unavailable and not expired and not busy and purchaseRemote ~= nil
        buy.Visible, status.Visible = selected~=nil, problem~=nil
        fitCheckout(selected~=nil,problem~=nil)
        buy.Active, buy.Selectable, buy.AutoButtonColor = enabled, enabled, enabled
        buy.BackgroundColor3 = if enabled then Ui.Selected else Ui.Raised
        buy.Text = if busy then (if russian then "Проверка…" else "Checking…")
            elseif russian then "Купить" else "Buy"
        local translated = statusText[problem] or (if problem then statusText.invalid_offer else nil)
        status.Text = if translated then translated[if russian then 2 else 1] else ""
        empty.Visible = isEmpty
        empty.Text = if hasPage then strings.empty else strings.noSections
        back.Visible = hasPage
        title.TextXAlignment = if hasPage then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
        title.TextWrapped = not hasPage
        title.Position = UDim2.fromOffset(if hasPage then 56 else 48, 0)
        title.Size = UDim2.new(1, if hasPage then -112 else -96, 1, 0)
        title.Text = if detailsOnly then strings.items .. " · " .. sectionName(activePage)
            elseif hasPage then sectionName(activePage)
            else tostring(data.title or strings.exchange)
        refreshGuide(detailsOnly)
    end

    local function resize()
        local width = math.clamp(viewport.AbsoluteSize.X - 12, 1, 780)
        local height = math.clamp(viewport.AbsoluteSize.Y - 12, 1, 465)
        card.Size = UDim2.fromOffset(width, height)
        wide = width >= 580
        local bodyWidth = math.max(1, width - 20)
        local offerWidth = if wide then math.floor(bodyWidth * .5) else bodyWidth
        offers.Size = UDim2.new(0, offerWidth, 1, 0)
        detailFrame.Position = UDim2.fromOffset(if wide then offerWidth + GAP else 0, 0)
        detailFrame.Size = UDim2.new(0, if wide then bodyWidth - offerWidth - GAP else bodyWidth, 1, 0)
        fitSections(sectionTiles, sectionTilesOrder, bodyWidth, math.max(0, height - 68))
        fitOfferGrid(offerGrid, offerWidth, 72, 101, 5)
        refresh()
    end

    local function selectOffer(recipe: any, button: TextButton, stroke: UIStroke, explicit: boolean)
        if selectedTile then selectedTile.BackgroundColor3 = Ui.Raised end
        if selectedStroke then selectedStroke.Color = Ui.Edge end
        selectedTile, selectedStroke = button, stroke
        button.BackgroundColor3 = Ui.Selected
        stroke.Color = Ui.BrightGold
        selected = recipe
        showProduct = explicit
        refresh()
    end

    local function clearDetail()
        local content = detail:FindFirstChild("Content")
        if content then content:Destroy() end
        rendered = nil
    end

    local function openPage(page: any)
        if page ~= activePage then
            clearDetail()
            activePage = page
            selected, selectedTile, selectedStroke = nil, nil, nil
            showProduct = false
            offers.CanvasPosition = Vector2.zero
            table.clear(itemLabels)
            for button in pairs(offerButtons) do
                if guide then guide.Forget(button) end
                button:Destroy()
            end
            table.clear(offerButtons)
            local suggested = 1
            if guide and guide.PageHasGoal(page) then
                for index, recipe in ipairs(page.recipes or {}) do
                    if guide.IsGoal(recipe) then suggested=index;break end
                end
            end
            for index, recipe in ipairs(page.recipes or {}) do
                local product = recipe.product or {}
                local slug = tostring(product.slug or "")
                local label = offerName(recipe)
                local button, stroke, itemLabel = offerTile(offerTiles, index, label, slug, "×" .. tostring(product.count or 1))
                itemLabels[itemLabel] = recipe
                offerButtons[button] = recipe
                button.Activated:Connect(function() selectOffer(recipe, button, stroke, true) end)
                if index == suggested then selectOffer(recipe, button, stroke, false) end
            end
        end
        refresh()
    end

    for index, page in ipairs(pages) do
        local button, sectionLabel = sectionTile(sectionTiles, index, sectionName(page), tostring(page.iconKey or ""))
        sectionLabels[sectionLabel] = page
        table.insert(sectionTilesOrder, button)
        button.Activated:Connect(function() openPage(page) end)
    end
    back.Activated:Connect(function()
        if not wide and showProduct then
            showProduct = false
        else
            activePage = nil
            clearDetail()
        end
        refresh()
    end)
    local locale = Language.Changed:Connect(function()
        strings = if Language.Current() == "ru-ru" then ru else en
        for label, recipe in itemLabels do label.Text = offerName(recipe) end
        for label, page in sectionLabels do label.Text = sectionName(page) end
        clearDetail()
        refresh()
    end)
    buy.Activated:Connect(function()
        local recipe, rpc = selected, purchaseRemote
        if not recipe or recipe.unavailable or expired or busy or not rpc or type(nextSeq) ~= "number" then return end
        local seq = nextSeq
        busy, notices[recipe] = true, nil
        refresh()
        task.spawn(function()
            local sent, result = pcall(rpc.InvokeServer, rpc, data.session, recipe.offerKey, seq)
            if not alive then return end
            busy = false
            if sent and type(result) == "table" then
                if type(result.nextSeq) == "number" then nextSeq = result.nextSeq end
                notices[recipe] = if result.ok then "bought" else result.error or "invalid_offer"
                if result.ok and guide then guide.Purchased(recipe.offerKey) end
                if result.error == "shop_expired" then
                    expired = true
                    if guide then guide.End() end
                end
            else
                notices[recipe] = "economy_unavailable"
            end
            refresh()
        end)
    end)
    gui.Destroying:Once(function() alive = false; locale:Disconnect() end)
    viewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    resize()
end

function Window.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes")
    local instance = remotes:FindFirstChild("NpcShopPurchase")
    if instance and instance:IsA("RemoteFunction") then purchaseRemote = instance
    else
        remotes.ChildAdded:Connect(function(child)
            if child.Name == "NpcShopPurchase" and child:IsA("RemoteFunction") then purchaseRemote = child end
        end)
    end
    Router.Register("blacksmith", function(envelope)
        open(playerGui, envelope.payload or {})
    end)
end

return table.freeze(Window)
