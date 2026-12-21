--!strict
-- A single dialogue card for speech and its options. Quest replies update the
-- active card or start navigation; they never replay the NPC's opening line.
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Guide = require(script.Parent:WaitForChild("QuestDirectionGuide"))
local Prompts = require(script.Parent:WaitForChild("NpcPromptController"))
local Modal = require(script.Parent:WaitForChild("NpcModal"))
local Text = require(script.Parent:WaitForChild("NpcText"))
local ShopUi = require(script.Parent:WaitForChild("ShopUi"))
local InputMode = require(script.Parent.Parent:WaitForChild("UiInputMode"))
local HeaderDrag = require(script.Parent.Parent:WaitForChild("WindowHeaderDrag"))
local QuestCard = require(script.Parent:WaitForChild("AuthoredQuestCard"))
local Presentation = require(Shared:WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local Footer = require(script.Parent:WaitForChild("QuestDialogueFooter"))
local Copy = require(script.Parent:WaitForChild("QuestJournalCopy"))
local Controller = {}
local started = false
local INK = Color3.fromRGB(242, 235, 221)
local GOLD = Color3.fromRGB(224, 185, 113)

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
    local authoredTracking, authoredRevision, navigationMuted = false, 0, false
    local activeDialog: ScreenGui? = nil
    local activeNpc: string? = nil
    local activeInteraction: string? = nil
    local questPosition = {} -- One local position for quest pages, never the NPC shop.
    local arrivals: {[string]: number} = {}
    player.CharacterRemoving:Connect(function()
        pending, activeTarget = nil, nil
        table.clear(arrivals)
        if not authoredTracking then Guide.Stop() end
    end)
    local function present(data: any, accepted: boolean?)
        if data.character and data.character~=player.Character then return end
        local npcId=if type(data.npcDefinitionId)=="string" then data.npcDefinitionId else nil
        local interactionId=if type(data.interactionId)=="string" then data.interactionId else nil
        if activeDialog and npcId and activeNpc==npcId and activeInteraction==interactionId then return end
        local destination = if type(data.targetNpcId) == "string" and data.targetNpcId ~= "" then data.targetNpcId else nil
        local arrivalAtOpen = if destination then arrivals[destination] or 0 else 0
        local revisionAtOpen = authoredRevision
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
        local quest = data.authoredQuest
        local questTitle: TextLabel? = nil
        local subtitleTop = 42
        if quest then
            local caption = label(card,"QuestTitle",14)
            caption.Position = UDim2.fromOffset(58,subtitleTop)
            caption.Size = UDim2.new(1,-108,0,20)
            caption.TextColor3 = Color3.fromRGB(205,199,184)
            caption.TextYAlignment = Enum.TextYAlignment.Top
            caption.TextTruncate = Enum.TextTruncate.None
            caption.RichText = false
            local fontLimit = Instance.new("UITextSizeConstraint")
            fontLimit.MinTextSize,fontLimit.MaxTextSize=8,14
            fontLimit.Parent=caption
            questTitle=caption
        end
        local options = if type(data.options) == "table" then data.options else {}
        local activeQuestChoice = false
        for _, option in ipairs(options) do
            if type(option)=="table" and option.type=="authored_quest_view"
                and (option.questStatus=="active" or option.questStatus=="ready") then
                activeQuestChoice=true
                break
            end
        end
        local questChoices = #options > 0
        for _, option in ipairs(options) do
            if type(option) ~= "table" or option.type ~= "authored_quest_view" then
                questChoices = false
                break
            end
        end
        local header: Frame? = nil
        if quest or data.questId ~= nil or questChoices then
            header = Instance.new("Frame")
            header.Name = "QuestDragHeader"
            header.Position = UDim2.fromOffset(0,0)
            header.Size = UDim2.new(1,-50,0,48)
            header.ZIndex = 2
            header.BackgroundTransparency = 1
            header.Parent = card
        end
        local instant = quest and quest.completionMode == "instant"
        local body = autoText(if instant then "QuestInstantReply" else "Dialogue",if instant then 18 else 16,1)
        body.TextTruncate=Enum.TextTruncate.None
        body.RichText=false
        local translateQuest = if quest then QuestCard.Mount(quest,autoText,content,accepted) else nil
        local footer: any = nil
        local function fitContent()
            local added = if footer then footer.Height() else 0
            local bodyTop = 49
            if questTitle then
                local screen = gui.AbsoluteSize
                local width = math.max(20,math.min(540,screen.X-28)-108)
                local ideal = math.ceil(TextService:GetTextSize(questTitle.Text,14,questTitle.Font,Vector2.new(width,10000)).Y)+3
                local maxHeight = math.clamp(math.floor(screen.Y*.30),29,112)
                local height = math.clamp(ideal,19,maxHeight)
                questTitle.TextScaled=ideal>maxHeight
                if questTitle.Size.Y.Offset~=height then questTitle.Size=UDim2.new(1,-108,0,height) end
                bodyTop=subtitleTop+height+7
                if header and header.Size.Y.Offset~=bodyTop-1 then header.Size=UDim2.new(1,-50,0,bodyTop-1) end
            end
            local contentHeight = bodyTop + 10 + added
            if content.Position.Y.Offset~=bodyTop then content.Position=UDim2.fromOffset(18,bodyTop) end
            if content.Size.Y.Offset ~= -contentHeight then content.Size = UDim2.new(1,-36,1,-contentHeight) end
            limit.MaxSize = Vector2.new(540,math.max(146,stack.AbsoluteContentSize.Y+contentHeight+10))
        end
        stack:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitContent)
        if questTitle then gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitContent) end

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
        if header then
            local home = card.Position
            local touch = InputMode.IsTouchLayout()
            gui.ClipToDeviceSafeArea = not touch
            local refitDrag = HeaderDrag.Bind(header,card,gui,home,questPosition,touch)
            local watch = InputMode.WatchLayout(function()
                local now = InputMode.IsTouchLayout()
                gui.ClipToDeviceSafeArea = not now
                refitDrag(home,now)
            end)
            gui.Destroying:Once(function() watch:Disconnect() end)
        end

        if quest or data.questId ~= nil then footer = Footer.Create(card,content,stack,fitContent) end
        local hint = if not footer then autoText("QuestStatus",13,901) else nil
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
        local questFailure = data.questFailure
        local routeUnavailable, waiting = false, false
        local replyId: string? = nil
        local function translate()
            title.Text = Text.Name(data.nameKey, data.actorKey, data.displayName)
            if questTitle then questTitle.Text=Copy.Get("assignment",Copy.Title(quest)) end
            body.Text = if quest then quest.text or "" else Text.Phrase(data.textKey)
            body.Visible = body.Text:find("%S")~=nil
            if translateQuest then translateQuest() end
            for button, option in pairs(actions) do
                button.Text = if option.localOkay then Copy.Get("ok") elseif option.quest then QuestCard.Label(option.quest)
                    else option.literal or Text.Phrase(option.key, Text.Phrase(Presentation.ContinueKey, "Continue"))
            end
            local message = if questFailure then QuestCard.Failure(questFailure)
                elseif routeUnavailable then Text.Phrase("quests.route_unavailable")
                elseif status == "failed" then (if Language.Current()=="ru-ru" then "Действие недоступно" else "Action unavailable") else ""
            if footer then footer.SetStatus(message)
            elseif hint then hint.Text, hint.Visible = message, message ~= "" end
            fitContent()
        end
        local function showRoute(target: any, path: any): boolean
            if typeof(target) ~= "Vector3" then return false end
            gui:Destroy()
            -- A prompt reached while this card or its reply was pending must
            -- not relight the same guide when the older route arrives.
            if navigationMuted or authoredTracking or authoredRevision ~= revisionAtOpen
                or (destination and (arrivals[destination] or 0) > arrivalAtOpen) then return true end
            activeTarget = destination
            Guide.Start(target, path, destination ~= nil, true)
            return true
        end

        local function addAction(option: any?, localOkay: boolean?)
            count += 1
            local button = Instance.new("TextButton")
            button.Name = if localOkay then "QuestOkay" elseif option then "Option_" .. count else "Continue"
            button.Size = UDim2.new(1, -6, 0, 40)
            if option and option.type == "authored_quest_view" then
                button.TextWrapped = true
                button.TextTruncate = Enum.TextTruncate.None
                button.AutomaticSize = Enum.AutomaticSize.Y
                local padding = Instance.new("UIPadding")
                padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
                padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
                padding.Parent = button
            end
            if option and option.type == "open_shop" and type(option.iconKey) == "string" and Icons.Has(option.iconKey) then
                -- Keep equal gutters around the centered title, including at mobile widths.
                local pad = Instance.new("UIPadding")
                pad.PaddingLeft, pad.PaddingRight = UDim.new(0,36), UDim.new(0,36)
                pad.Parent = button
                local shopIcon = mount(button,"ShopIcon",option.iconKey,26)
                shopIcon.AnchorPoint = Vector2.new(0,.5)
                shopIcon.Position = UDim2.new(0,-31,.5,0)
                button.TextTruncate = Enum.TextTruncate.AtEnd
            end
            button.LayoutOrder = count
            button.Font = Enum.Font.GothamBold
            button.TextSize = 15
            button.TextColor3 = Color3.fromRGB(28, 25, 19)
            button.BackgroundColor3 = GOLD
            if activeQuestChoice and option and option.type=="open_shop" then
                button.BackgroundColor3,button.TextColor3=ShopUi.Raised,ShopUi.Ink
            end
            Text.Manual(button)
            local questAction = option ~= nil and type(option.type) == "string" and option.type:match("^authored_quest_") ~= nil
            actions[button] = {key = option and option.labelKey or Presentation.ContinueKey,
                literal = option and option.label, quest = if questAction then option else nil,localOkay=localOkay}
            local back = option ~= nil and option.type == "authored_quest_back"
            if footer and (localOkay or not option or back or option.type=="authored_quest_act" or option.type=="quest_continue") then
                footer.Add(button,back)
            else
                button.Parent = choices
            end
            button.Activated:Connect(function()
                if waiting then return end
                if localOkay then gui:Destroy();return end
                if not option then
                    if not showRoute(data.target, data.path) then gui:Destroy() end
                    return
                end
                if questAction then
                    waiting, replyId = true, option.id
                    for action in pairs(actions) do action.Interactable = false end
                    local request = {id=option.id,apply=function(result: any)
                        if result.close == true then gui:Destroy();return end
                        if type(result.view) == "table" then
                            local nextQuest = result.view.authoredQuest
                            local confirmed = option.questIntent=="accept" and quest~=nil and type(nextQuest)=="table"
                                and nextQuest.id==quest.id and (nextQuest.status=="active" or nextQuest.status=="ready")
                                and result.reason==nil and result.view.questFailure==nil
                            present(result.view,confirmed)
                            return
                        end
                        questFailure = result.reason or "quest_unavailable"
                        translate()
                    end}
                    pending = request
                    task.delay(6,function()
                        if pending ~= request then return end
                        pending = nil
                        request.apply({reason="quest_unavailable"})
                    end)
                    selected:FireServer(option.id)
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
                        status = result.status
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
        if accepted then
            addAction(nil,true)
        else
            for _, option in ipairs(data.options or {}) do
                if type(option) ~= "table" or type(option.id) ~= "string" then continue end
                if option.type == "open_shop" and (type(option.label) ~= "string" or not option.label:find("%S")) then continue end
                addAction(option)
            end
        end
        if count == 0 and not quest then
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
        if type(data) ~= "table" then return end
        if data.kind == "authored_quest_journal" then return end
        if data.kind == "authored_quest_guide" then
            local revision = data.revision
            if type(revision) ~= "number" or revision % 1 ~= 0 or revision <= authoredRevision then return end
            -- Authored progress is scoped to the player session, not a respawn.
            -- One visual follows the new root; legacy dialog replies cannot recapture it.
            authoredRevision, authoredTracking, navigationMuted = revision, data.tracking == true, data.muted == true
            activeTarget = nil
            if not navigationMuted and authoredTracking and typeof(data.target) == "Vector3" then Guide.Start(data.target,nil,true)
            else Guide.Stop() end
            return
        end
        if player:GetAttribute("CharacterCreationPending") then return end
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
        if data.kind == "quest_result" or data.kind == "authored_quest_reply" then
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
