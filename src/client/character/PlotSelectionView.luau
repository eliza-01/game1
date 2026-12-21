--!strict
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local PlotVolume = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("world"):WaitForChild("PlotVolumeContract"))
local Camera = require(script.Parent:WaitForChild("CameraController"))
local HousePreview = require(script.Parent:WaitForChild("PlotHousePreview"))
local Request = require(script.Parent:WaitForChild("CharacterCreationRequest"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))

local View = {}
local GOLD = Color3.fromRGB(215, 179, 115)
local DARK = Color3.fromRGB(17, 24, 30)

local function corner(gui: GuiObject, radius: number)
    local round = Instance.new("UICorner")
    round.CornerRadius = UDim.new(0, radius)
    round.Parent = gui
end

function View.Create(parent: ScreenGui, remoteFor: (string) -> RemoteFunction?, cover: (boolean) -> (), canBack: boolean?)
    local preview = HousePreview.Create()
    local height = if canBack == false then 124 else 162
    local authored: {[number]: any} = {}
    local data = Shared:FindFirstChild("PlotCameraData")
    if data and data:IsA("StringValue") then
        for _, row in HttpService:JSONDecode(data.Value) do authored[row.plotIndex] = row end
    end
    local panel = Instance.new("Frame")
    panel.Name = "ArrivalPlotPicker"
    panel.AnchorPoint = Vector2.new(0.5, 1)
    panel.Position = UDim2.new(0.5, 0, 1, -24)
    panel.Size = UDim2.new(1,-28,0,height)
    panel.BackgroundColor3 = DARK
    panel.BackgroundTransparency = 0.06
    panel.Visible = false
    panel.Parent = parent
    corner(panel, 15)
    local constraint = Instance.new("UISizeConstraint")
    constraint.MaxSize = Vector2.new(490,height)
    constraint.Parent = panel

    local function label(name: string, y: number, height: number, size: number): TextLabel
        local item = Instance.new("TextLabel")
        item.Name = name
        item.Size = UDim2.new(1, -20, 0, height)
        item.Position = UDim2.fromOffset(10, y)
        item.BackgroundTransparency = 1
        item.Font = Enum.Font.GothamBold
        item.TextSize = size
        item.TextWrapped = true
        item.TextColor3 = GOLD
        item:SetAttribute("Game1ManualLocale", true)
        item.Parent = panel
        return item
    end
    local title = label("PlotTitle", 8, 24, 19)
    local status = label("PlotStatus", 35, 29, 13)

    local claimRing: UIStroke? = nil
    local function button(name: string, pos: UDim2, size: UDim2, primary: boolean): TextButton
        local item = Instance.new("TextButton")
        item.Name = name
        item.Position = pos
        item.Size = size
        item.BackgroundColor3 = if primary then DARK else Color3.fromRGB(39, 51, 58)
        item.TextColor3 = GOLD
        item.Font = Enum.Font.GothamBold
        item.TextSize = 15
        item.TextWrapped = true
        item:SetAttribute("Game1ManualLocale", true)
        item.Parent = panel
        corner(item, 8)
        if primary then
            local ring = Instance.new("UIStroke")
            ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            ring.Thickness = 1
            ring.Color = GOLD
            ring.Parent = item
            claimRing = ring
        end
        return item
    end
    local prev = button("PreviousPlot", UDim2.fromOffset(12, 67), UDim2.fromOffset(49, 44), false)
    local nextPlot = button("NextPlot", UDim2.new(1, -61, 0, 67), UDim2.fromOffset(49, 44), false)
    local claim = button("ClaimPlot", UDim2.fromOffset(69, 67), UDim2.new(1, -138, 0, 44), true)
    local back = if canBack ~= false then button("BackToCharacters",UDim2.fromOffset(12,117),UDim2.new(1,-24,0,34),false) else nil
    prev.Text, nextPlot.Text = "‹", "›"

    local visible, busy, framed = false, false, false
    local token = 0
    local plots: {number} = {}
    local cursor = 1
    local viewed: number? = nil
    local notice: string? = nil
    local debugHouseUnavailable = false

    local function enabled(item: TextButton, value: boolean)
        item.Interactable = value
        item.AutoButtonColor = value
        item.BackgroundTransparency = if value then 0 else 0.55
        if item == claim and claimRing then claimRing.Transparency = if value then 0 else 0.55 end
    end
    local function draw()
        local index = plots[cursor]
        title.Text = if index then Language.Translate("creation.plot_number", {number = string.format("%02d", index)})
            else Language.Translate("creation.plot_title")
        status.Text = if notice then Language.Translate(notice)
            elseif busy then Language.Translate("creation.plot_loading")
            elseif debugHouseUnavailable then (if Language.Current() == "ru-ru"
                then "Тестовый дом недоступен. Показаны обычные участки." else "Test house unavailable. Showing standard plots.")
            elseif viewed then string.format("%d / %d", cursor, #plots)
            else Language.Translate("creation.plot_empty")
        claim.Text = Language.Translate(if viewed then "creation.plot_claim" else "creation.retry")
        if back then back.Text = Language.Translate("creation.plot_back") end
        enabled(prev, not busy and #plots > 1)
        enabled(nextPlot, not busy and #plots > 1)
        enabled(claim, not busy)
        if back then enabled(back,not busy) end
    end

    local function run(action: string)
        if not visible or busy then return end
        busy = true
        local epoch = token
        local function current(): boolean return visible and token == epoch end
        local function setPlots(values: {number})
            plots = values
            cursor = math.clamp(cursor, 1, math.max(1, #plots))
            viewed = nil
        end
        notice = nil
        draw()
        task.spawn(function()
            local remote = remoteFor("CharacterArrivalPlot")
            local function call(name: string, index: number?): any?
                if not remote or not current() then return nil end
                local ok, response = Request.Invoke(remote, current, 25, name, index)
                return if ok and type(response) == "table" then response else nil
            end
            local reply = call(action, plots[cursor])
            if not current() then return end
            if reply and reply.ok and (action == "claim" or action == "back") then
                cover(true)
                -- The replicated stage owns the actual handoff.
                return
            end
            if reply and type(reply.plots) == "table" then
                preview.Clear()
                setPlots(reply.plots)
                if action == "list" then
                    debugHouseUnavailable = reply.debugHouseUnavailable == true
                    if type(reply.preferredPlot) == "number" then
                        local preferred = table.find(plots,reply.preferredPlot)
                        if preferred then cursor = preferred end
                    end
                else
                    notice = "creation.plot_taken"
                end
                if plots[cursor] then
                    if action == "view" then task.wait(0.16) end
                    reply = call("view", plots[cursor])
                else
                    reply = nil
                    notice = "creation.plot_empty"
                end
            end
            if not current() then return end
            if reply and reply.ok and typeof(reply.frame) == "CFrame" and typeof(reply.size) == "Vector3" then
                local name = string.format("%02d", plots[cursor])
                local volume: BasePart? = nil
                local houses: Instance? = nil
                local house: Model? = nil
                local deadline = os.clock() + 1.5
                repeat
                    local root = Workspace:FindFirstChild("Plots")
                    local folder = root and root:FindFirstChild(name)
                    volume = PlotVolume.Volume(folder, Workspace)
                    houses = folder and folder:FindFirstChild("Houses")
                    local gui = parent.Parent
                    local source = gui and gui:FindFirstChild("Game1ArrivalHousePreview")
                    if reply.hasHouse and source and source:IsA("Model") and source:GetAttribute("Game1PlotIndex") == plots[cursor]
                        and (not reply.debugHouseSlug or source:GetAttribute("Game1RealEstateSlug") == reply.debugHouseSlug) then
                        house = source
                    end
                    if (volume and houses and (not reply.hasHouse or house)) or os.clock() >= deadline then break end
                    task.wait(0.05)
                until not current()
                if not current() then return end
                if reply.debugHouseSlug and not house then
                    preview.Clear()
                    notice = "creation.plot_failed"
                elseif Camera.ShowPlotView(reply.frame, reply.size, if framed then 0.55 else 0, authored[plots[cursor]]) then
                    preview.Show(houses, house)
                    viewed = plots[cursor]
                    framed = true
                    cover(false)
                else
                    notice = "creation.plot_failed"
                end
            elseif reply and type(reply.plots) == "table" then
                setPlots(reply.plots)
                notice = "creation.plot_taken"
            elseif not notice then
                notice = "creation.plot_failed"
            end
            busy = false
            draw()
        end)
    end
    local function step(direction: number)
        if busy or #plots < 2 then return end
        cursor = (cursor - 1 + direction) % #plots + 1
        viewed = nil
        run("view")
    end
    prev.Activated:Connect(function() step(-1) end)
    nextPlot.Activated:Connect(function() step(1) end)
    claim.Activated:Connect(function() run(if viewed then "claim" else "list") end)
    if back then back.Activated:Connect(function() run("back") end) end
    local language = Language.Changed:Connect(function() if visible then draw() end end)
    parent.Destroying:Once(function()
        token += 1
        visible = false
        preview.Clear()
        language:Disconnect()
    end)
    return {
        SetVisible = function(active: boolean)
            token += 1
            preview.Clear()
            panel.Visible = active
            visible, busy, framed = active, false, false
            plots, cursor, viewed, notice, debugHouseUnavailable = {}, 1, nil, nil, false
            if active then run("list") end
        end,
    }
end

-- Guests use the same picker and camera without loading the editor or roster.
function View.StartStandalone(gui: ScreenGui, player: Player, playerGui: Instance,
    remoteFor: (string) -> RemoteFunction?, cover: (boolean) -> ())
    local picker = View.Create(gui,remoteFor,cover,false)
    local shown, finishing = false,false
    local function sync()
        local status = player:GetAttribute("CharacterCreationStatus")
        if status == "plot_selection" and not shown then
            shown = true
            picker.SetVisible(true)
        elseif status == "world" and not finishing then
            finishing = true
            picker.SetVisible(false)
            cover(true)
            task.spawn(function()
                while gui.Parent and not Camera.ClearCreationView() do RunService.RenderStepped:Wait() end
                if not gui.Parent then return end
                cover(false)
                task.wait(0.25)
                if gui.Parent then gui:Destroy() end
            end)
        end
    end
    local connection = player:GetAttributeChangedSignal("CharacterCreationStatus"):Connect(sync)
    gui.Destroying:Once(function()
        connection:Disconnect()
        playerGui:SetAttribute("Game1CharacterSceneInputBlocked",false)
    end)
    sync()
end

return table.freeze(View)
