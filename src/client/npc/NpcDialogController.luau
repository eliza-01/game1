--!strict
-- A single dialogue card for speech and its options. Quest replies update the
-- active card or start navigation; they never replay the NPC's opening line.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Items = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Guide = require(script.Parent:WaitForChild("QuestDirectionGuide"))
local Prompts = require(script.Parent:WaitForChild("NpcPromptController"))
local Modal = require(script.Parent:WaitForChild("NpcModal"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local ShopUi = require(script.Parent:WaitForChild("ShopUi"))
local QuestText = require(script.Parent:WaitForChild("PurchaseQuestText"))
local Presentation = require(Shared:WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local Controller = {}
local started = false
local INK = Color3.fromRGB(242, 235, 221)
local GOLD = Color3.fromRGB(224, 185, 113)

-- Presentation only. The standalone icon binding is available before a tool
-- has a published catalog item; it is never used to resolve shop or reward data.
local previewSlugs: {[string]: string} = {["quests.axe"] = "newbie_axe", ["quests.pickaxe"] = "newbie_pickaxe"}
local function toolIcon(key: string): string?
    local slug = previewSlugs[key]
    if not slug then return nil end
    local item = Items.GetBySlug(slug)
    if item and not item.retired and type(item.iconKey) == "string" and Icons.Has(item.iconKey) then
        return item.iconKey
    end
    return if Icons.Has(slug) then slug else nil
end

local function label(parent: GuiObject, name: string, size: number): TextLabel
    local text = Instance.new("TextLabel")
    text.Name = name
    text.BackgroundTransparency = 1
    text.Font = Enum.Font.GothamMedium
    text.TextColor3 = INK
    text.TextSize = size
    text.TextWrapped = true
    text.TextXAlignment = Enum.TextXAlignment.Left
    Text.Manual(text)
    text.Parent = parent
    return text
end

local function mount(parent: GuiObject, name: string, key: string, size: number): Frame
    local icon = Instance.new("Frame")
    icon.Name = name
    icon.Size = UDim2.fromOffset(size, size)
    icon.BackgroundTransparency = 1
    icon.Parent = parent
    Icons.Mount(icon, key)
    return icon
end

function Controller.Start()
    if started then return end
    started = true
    Prompts.Start()
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
    local opened = remotes and remotes:WaitForChild("NpcDialogOpened", 15)
    local selected = remotes and remotes:WaitForChild("NpcInteractionSelect", 15)
    if not opened or not opened:IsA("RemoteEvent") or not selected or not selected:IsA("RemoteEvent") then return end

    local pending: {id: string, apply: (any) -> ()}? = nil
    local activeTarget: string? = nil
    local activeDialog: ScreenGui? = nil
    local activeNpc: string? = nil
    local activeInteraction: string? = nil
    local arrivals: {[string]: number} = {}
    player.CharacterRemoving:Connect(function()
        pending, activeTarget = nil, nil
        table.clear(arrivals)
        Guide.Stop()
    end)
    local function present(data: any)
        if data.character and data.character~=player.Character then return end
        local npcId=if type(data.npcDefinitionId)=="string" then data.npcDefinitionId else nil
        local interactionId=if type(data.interactionId)=="string" then data.interactionId else nil
        if activeDialog and npcId and activeNpc==npcId and activeInteraction==interactionId then return end
        local destination = if type(data.targetNpcId) == "string" and data.targetNpcId ~= "" then data.targetNpcId else nil
        local arrivalAtOpen = if destination then arrivals[destination] or 0 else 0
        local gui = Instance.new("ScreenGui")
        gui.Name = "Game1NpcDialog"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 90
        gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
        activeDialog,activeNpc,activeInteraction=gui,npcId,interactionId
        Modal.Show(gui)
        gui.Parent=playerGui

        local overlay = Instance.new("TextButton")
        overlay.Name = "DialogOverlay"
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BackgroundColor3 = Color3.new(0, 0, 0)
        overlay.BackgroundTransparency = 0.2
        overlay.BorderSizePixel = 0
        overlay.Text = ""
        overlay.AutoButtonColor = false
        overlay.Selectable = false
        overlay.Modal = true
        overlay.Parent = gui

        local card = Instance.new("Frame")
        card.Name = "DialogueCard"
        card.AnchorPoint = Vector2.new(0.5, 0.5)
        card.Position = UDim2.fromScale(0.5, 0.5)
        card.Size = UDim2.new(1, -28, 0.90, 0)
        card.BackgroundColor3 = Color3.fromRGB(20, 26, 32)
        card.Active = true
        card.Parent = gui
        local limit = Instance.new("UISizeConstraint")
        limit.Parent = card
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 14)
        corner.Parent = card

        local badge = mount(card, "DialogueIcon", "Dialogue", 32)
        badge.Position = UDim2.fromOffset(18, 10)
        local title = label(card, "NpcName", 23)
        title.Position = UDim2.fromOffset(58, 10)
        title.Size = UDim2.new(1, -108, 0, 32)
        local content = ShopUi.scroll(card,"DialogueContent")
        content.Position = UDim2.fromOffset(18,49)
        content.Size = UDim2.new(1,-36,1,-59)
        local stack = Instance.new("UIListLayout")
        stack.SortOrder = Enum.SortOrder.LayoutOrder
        stack.Padding = UDim.new(0,8)
        stack.Parent = content
        local function autoText(name, size, order)
            local widget = label(content,name,size)
            widget.LayoutOrder = order
            widget.Size = UDim2.new(1,-5,0,0)
            widget.AutomaticSize = Enum.AutomaticSize.Y
            return widget
        end
        local body = autoText("Dialogue",16,1)
        local function fitContent()
            limit.MaxSize = Vector2.new(540,math.max(146,stack.AbsoluteContentSize.Y+69))
        end
        stack:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitContent)

        local close = Instance.new("TextButton")
        close.Name = "Close"
        close.Position = UDim2.new(1, -48, 0, 5)
        close.Size = UDim2.fromOffset(42, 42)
        close.BackgroundTransparency = 1
        close.Text = "×"
        close.TextSize = 23
        close.TextColor3 = INK
        close.Parent = card
        close.Activated:Connect(function() gui:Destroy() end)

        local toolLabels: {[TextLabel]: string} = {}
        local rewardLabels: {[TextLabel]: any} = {}
        if data.purchaseTutorial==true then
            local rewards = if type(data.questRewards)=="table" then data.questRewards else {}
            for i, reward in ipairs(rewards) do
                if type(reward)~="table" or type(reward.slug)~="string" or type(reward.quantity)~="number"
                    or reward.quantity<=0 or reward.quantity%1~=0 then continue end
                local row = ShopUi.frame(content,"QuestReward_"..i)
                row.LayoutOrder = 2+i
                row.Size = UDim2.new(1,-5,0,34)
                local icon = ShopUi.itemIcon(row,reward.slug,31)
                icon.Position = UDim2.fromOffset(0,1)
                local caption = label(row,"RewardCaption",15)
                caption.Position = UDim2.fromOffset(40,0)
                caption.Size = UDim2.new(1,-40,1,0)
                rewardLabels[caption] = reward
            end
        else
            local tools = data.toolKeys or {}
            local toolStrip = ShopUi.frame(content,"ToolPreviews")
            toolStrip.LayoutOrder = 2
            toolStrip.Size = UDim2.new(1,-4,0,40)
            for i, key in ipairs(tools) do
                if type(key)~="string" then continue end
                local tool = ShopUi.frame(toolStrip,"Tool_"..i)
                local scale = math.min(.5,1/#tools)
                tool.Position = UDim2.new((i-1)*scale,0,0,0)
                tool.Size = UDim2.new(scale,-6,1,0)
                local iconKey = toolIcon(key)
                if iconKey then mount(tool,"ToolIcon",iconKey,36) end
                local caption = label(tool,"ToolCaption",14)
                local offset = if iconKey then 42 else 0
                caption.Position = UDim2.fromOffset(offset,0)
                caption.Size = UDim2.new(1,-offset,1,0)
                toolLabels[caption] = key
            end
            toolStrip.Visible = next(toolLabels)~=nil
        end

        local instruction = autoText("QuestInstruction",16,900)
        instruction.Font = Enum.Font.GothamBold
        instruction.TextColor3 = GOLD
        local hint = autoText("QuestStatus",13,901)
        local choices = ShopUi.frame(content,"Options")
        choices.LayoutOrder = 902
        choices.Size = UDim2.new(1,-5,0,0)
        choices.AutomaticSize = Enum.AutomaticSize.Y
        local list = Instance.new("UIListLayout")
        list.SortOrder = Enum.SortOrder.LayoutOrder
        list.Padding = UDim.new(0,6)
        list.Parent = choices

        local actions: {[TextButton]: any} = {}
        local count = 0
        local status: string?
        local failure: string?
        local routeUnavailable, waiting = false, false
        local replyId: string? = nil
        local function translate()
            title.Text = Text.Name(data.nameKey, data.actorKey, data.displayName)
            body.Text = Text.Phrase(data.textKey)
            for caption, key in pairs(toolLabels) do caption.Text = Text.Phrase(key) end
            for caption, reward in pairs(rewardLabels) do
                local item = Items.GetBySlug(reward.slug)
                local fallback = if item and type(item.name)=="string" and item.name~="" then item.name else reward.slug
                caption.Text = Text.Phrase("items."..reward.slug,fallback).." ×"..reward.quantity
            end
            instruction.Text = if data.purchaseTutorial==true then QuestText.Instruction(Language.Current(),data.questId) else ""
            instruction.Visible = instruction.Text~=""
            for button, option in pairs(actions) do
                button.Text = option.literal or (if option.acceptsPurchase then QuestText.Accept(Language.Current())
                    else Text.Phrase(option.key, Text.Phrase(Presentation.ContinueKey, "Continue")))
            end
            local message = if routeUnavailable then Text.Phrase("quests.route_unavailable")
                elseif status then QuestText.Status(Language.Current(), status, failure) else ""
            hint.Text, hint.Visible = message, message ~= ""
            fitContent()
        end
        local function showRoute(target: any, path: any): boolean
            if typeof(target) ~= "Vector3" then return false end
            gui:Destroy()
            -- A prompt reached while this card or its reply was pending must
            -- not relight the same guide when the older route arrives.
            if destination and (arrivals[destination] or 0) > arrivalAtOpen then return true end
            activeTarget = destination
            Guide.Start(target, path, destination ~= nil)
            return true
        end

        local function addAction(option: any?)
            count += 1
            local button = Instance.new("TextButton")
            button.Name = if option then "Option_" .. count else "Continue"
            button.Size = UDim2.new(1, -6, 0, 40)
            button.LayoutOrder = count
            button.Font = Enum.Font.GothamBold
            button.TextSize = 15
            button.TextColor3 = Color3.fromRGB(28, 25, 19)
            button.BackgroundColor3 = GOLD
            Text.Manual(button)
            actions[button] = {key = option and option.labelKey or Presentation.ContinueKey,
                literal = option and option.label, acceptsPurchase = option and option.acceptsPurchase == true}
            button.Parent = choices
            button.Activated:Connect(function()
                if waiting then return end
                if not option then
                    if not showRoute(data.target, data.path) then gui:Destroy() end
                    return
                end
                if option.type ~= "quest_continue" then
                    gui:Destroy()
                    selected:FireServer(option.id)
                    return
                end
                waiting = true
                replyId = option.id
                for action in pairs(actions) do action.Interactable = false end
                local request = {
                    id = option.id,
                    apply = function(result: any)
                        if showRoute(result.target, result.path) then return end
                        status, failure = result.status, result.failure
                        routeUnavailable = status == "accepted" or status == "navigation"
                        translate()
                    end,
                }
                pending = request
                task.delay(6, function()
                    if pending ~= request then return end
                    pending = nil
                    request.apply({status = "failed"})
                end)
                selected:FireServer(option.id)
            end)
        end
        for _, option in ipairs(data.options or {}) do
            if type(option) ~= "table" or type(option.id) ~= "string" then continue end
            if option.type == "open_shop" and (type(option.label) ~= "string" or not option.label:find("%S")) then continue end
            addAction(option)
        end
        if count == 0 then
            routeUnavailable = data.questId ~= nil and typeof(data.target) ~= "Vector3"
            addAction()
        end
        local changed = Language.Changed:Connect(translate)
        gui.Destroying:Once(function()
            if activeDialog==gui then activeDialog,activeNpc,activeInteraction=nil,nil,nil end
            changed:Disconnect()
            if pending and pending.id == replyId then pending = nil end
        end)
        translate()
    end
    opened.OnClientEvent:Connect(function(data)
        if type(data) ~= "table" or player:GetAttribute("CharacterCreationPending") then return end
        if data.kind == "quest_route_reached" then
            local id = data.targetNpcId
            if data.character == player.Character and type(id) == "string" then
                arrivals[id] = (arrivals[id] or 0) + 1
                if activeTarget == id then
                    activeTarget = nil
                    Guide.Stop()
                end
            end
            return
        end
        if data.kind == "quest_result" then
            local request = pending
            if request and request.id == data.id then
                pending = nil
                request.apply(data)
            end
            return
        end
        present(data)
    end)
end

return table.freeze(Controller)
