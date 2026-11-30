-- Authorized Studio / published debug only. No collection until Start is pressed.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Options = require(Shared:WaitForChild("GameOptions"))
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Dock = require(script.Parent:WaitForChild("StudioDebugDock"))
local Streamer = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LocationWorldStreamer"))
local MnpcView = require(script.Parent:WaitForChild("MnpcStatusView"))
local Probe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Snapshot = require(script.Parent:WaitForChild("PerformanceSnapshot"))
local Controller = {}
local started = false

local function make(parent, class, fields)
    local obj = Instance.new(class)
    for key, value in pairs(fields) do obj[key] = value end
    obj.Parent = parent
    return obj
end
local function button(parent, name, size, position)
    local obj = make(parent, "TextButton", {Text=name, Size=size, Position=position,
        BackgroundColor3=Color3.fromRGB(32,44,56), TextColor3=Color3.fromRGB(240,247,250),
        Font=Enum.Font.GothamSemibold, TextSize=13, BorderSizePixel=0})
    make(obj,"UICorner",{CornerRadius=UDim.new(0,6)})
    return obj
end
local function reportText(report)
    local lines = {string.format("Capture %.1f s | snapshot %s", report.seconds, report.gauges.snapshot),
        "Heartbeat interval (ms; not CPU)", string.format("p50 %.2f | p95 %.2f | p99 %.2f | max %.2f", report.heartbeatMs.p50, report.heartbeatMs.p95, report.heartbeatMs.p99, report.heartbeatMs.max),
        string.format("Frames %d / sampled %d", report.heartbeatMs.count, report.heartbeatMs.sampled),
        string.format("LOD callback (ms) p50 %.2f | p95 %.2f | p99 %.2f", report.callbackElapsedMs.p50, report.callbackElapsedMs.p95, report.callbackElapsedMs.p99),
        string.format("Queue residence (ms) p95 %.2f | n=%d", report.queueResidenceMs.p95, report.queueResidenceMs.count),
        string.format("Desired to actual (ms) p95 %.2f | n=%d", report.desiredToActualMs.p95, report.desiredToActualMs.count)}
    for _, group in ipairs({{"END",report.gauges},{"COUNTERS",report.counters},{"PEAKS",report.peaks}}) do
        lines[#lines+1] = "\n" .. group[1]
        local keys = {}
        for key in pairs(group[2]) do keys[#keys+1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local value = group[2][key]
            lines[#lines+1] = key .. ": " .. (if type(value)=="number" then string.format("%.2f",value) else tostring(value))
        end
    end
    return table.concat(lines,"\n")
end

function Controller.Start()
    if started or not Access.ClientAllowed() then return end
    started = true
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
    local screen = make(playerGui,"ScreenGui",{
        Name="Game1LodDiagnostics", ResetOnSpawn=false})
    local launcher = button(screen,"LD",UDim2.fromOffset(44,44),Dock.ButtonPosition("LD"))
    local panel = make(screen,"Frame",{Visible=false, Size=UDim2.fromOffset(350,390),
        BackgroundColor3=Color3.fromRGB(17,23,31), BorderSizePixel=0})
    make(panel,"UICorner",{CornerRadius=UDim.new(0,8)})
    local toggle = button(panel,"Start capture",UDim2.new(.5,-12,0,36),UDim2.fromOffset(8,8))
    local mnpcStatus = button(panel,"MNPC status",UDim2.new(.5,-12,0,36),UDim2.new(.5,4,0,8))
    local scroll = make(panel,"ScrollingFrame",{Position=UDim2.fromOffset(8,52),Size=UDim2.new(1,-16,1,-60),
        BackgroundTransparency=1, BorderSizePixel=0, ScrollBarThickness=5,
        CanvasSize=UDim2.fromOffset(0,0), AutomaticCanvasSize=Enum.AutomaticSize.Y})
    local text = make(scroll,"TextLabel",{Size=UDim2.new(1,-8,0,0),AutomaticSize=Enum.AutomaticSize.Y,
        BackgroundTransparency=1,TextColor3=Color3.fromRGB(240,247,250),Font=Enum.Font.Code,TextSize=13,
        TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,
        Text="Performance + Runtime LOD · start, close panel, run scenario, reopen and stop. Results are local; JSON in client Output."})
    -- MNPC uses explicit row heights and CanvasSize; unlike a single autosizing
    -- TextLabel, the last row is reachable even on a small touch viewport.
    local mnpcScroll = make(panel,"ScrollingFrame",{Visible=false, Active=true, ScrollingEnabled=true,
        ScrollingDirection=Enum.ScrollingDirection.Y, Position=UDim2.fromOffset(8,52),Size=UDim2.new(1,-16,1,-60),
        BackgroundTransparency=1, BorderSizePixel=0, ScrollBarThickness=6,
        ScrollBarImageColor3=Color3.fromRGB(135,155,175), CanvasSize=UDim2.fromOffset(0,0),
        AutomaticCanvasSize=Enum.AutomaticSize.None})
    local qa
    local qaOk, qaResult=pcall(function()
        return require(script.Parent:WaitForChild("RuntimeAcceptancePanel")).Mount(panel,playerGui)
    end)
    if qaOk then qa=qaResult else warn("[M705][qa] optional panel unavailable: "..tostring(qaResult)) end
    if qa then
        toggle.Size=UDim2.new(1/3,-8,0,36)
        mnpcStatus.Size=UDim2.new(1/3,-8,0,36)
        mnpcStatus.Position=UDim2.new(1/3,4,0,8)
        local qaButton=button(panel,"QA",UDim2.new(1/3,-8,0,36),UDim2.new(2/3,4,0,8))
        qaButton.Activated:Connect(function()
            scroll.Visible=false; mnpcScroll.Visible=false; qa.show()
        end)
    end
    local function renderMnpc(view)
        if qa then qa.view.Visible=false end
        mnpcScroll:ClearAllChildren()
        local y = 0
        local function line(parent, value, x, top, height, strong, color)
            return make(parent,"TextLabel",{Text=value,Position=UDim2.fromOffset(x,top),Size=UDim2.new(1,-x-4,0,height),
                BackgroundTransparency=1,Font=strong and Enum.Font.GothamSemibold or Enum.Font.Gotham,
                TextSize=12,TextColor3=color or Color3.fromRGB(231,239,245),TextWrapped=true,
                TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Center})
        end
        local muted = Color3.fromRGB(164,183,198)
        for i, value in ipairs(view.summary) do
            line(mnpcScroll,value,2,y,24,i<=4,i>4 and muted or nil).Size = UDim2.new(1,-12,0,24)
            y = y + 24
        end
        for _, group in ipairs(view.groups) do
            line(mnpcScroll,string.format("%s (%d)",group.name,#group.rows),2,y,24,true).Size = UDim2.new(1,-12,0,24)
            y = y + 24
            for _, row in ipairs(group.rows) do
                local card = make(mnpcScroll,"Frame",{Position=UDim2.fromOffset(0,y),Size=UDim2.new(1,-10,0,80),
                    BackgroundColor3=Color3.fromRGB(28,37,48),BorderSizePixel=0})
                make(card,"UICorner",{CornerRadius=UDim.new(0,6)})
                line(card,row.title,6,2,20,true)
                line(card,row.status,6,22,18,true)
                line(card,row.resources,6,40,18,false,muted)
                line(card,row.server,6,58,20,false,muted)
                y = y + 84
            end
        end
        mnpcScroll.CanvasSize = UDim2.fromOffset(0,y)
        mnpcScroll.CanvasPosition = Vector2.new(0,0)
        scroll.Visible = false
        mnpcScroll.Visible = true
    end
    local function showCapture()
        if qa then qa.view.Visible=false end
        mnpcScroll.Visible = false
        scroll.Visible = true
    end
    local recording = false
    local lodRecording = false
    local initial = nil
    local lodReason = nil
    local function syncPanel()
        panel.Visible = playerGui:GetAttribute("Game1DebugPanelOpen") == "LD"
    end
    launcher.Activated:Connect(function()
        playerGui:SetAttribute("Game1DebugPanelOpen", if panel.Visible then "" else "LD")
    end)
    playerGui:GetAttributeChangedSignal("Game1DebugPanelOpen"):Connect(syncPanel)
    syncPanel()
    mnpcStatus.Activated:Connect(function()
        local snapshot, reason = Streamer.MnpcStatus()
        renderMnpc(MnpcView.Build(snapshot,Options.MnpcDemandEnabled(),reason))
    end)
    toggle.Activated:Connect(function()
        if qa and qa.isActive() then return end
        showCapture()
        if recording then
            recording = false
            toggle.Text = "Start capture"
            local report = Probe.Finish()
            local lod = lodRecording and Streamer.FinishDiagnostics() or nil
            lodRecording = false
            if not report then text.Text = "Capture no longer active"; return end
            -- Boundary inventory runs after both captures stop, never during sampling.
            report.before = initial
            initial = nil
            report.after = Snapshot.Read()
            report.after.lod = Streamer.PerformanceState()
            report.lod = lod
            report.lodUnavailable = lodReason
            local h = report.heartbeat
            local lines = {string.format("Performance %.1f s | frames %d", report.seconds,h.count),
                string.format("Heartbeat mean %.2f | max %.2f ms",h.meanMs,h.maxMs),
                string.format("Runtime manifest: %s", tostring(report.after.lod.runtimeManifest)),
                string.format("World sockets: %s", if report.after.worldSocketsEnabled then "ON" else "OFF (A/B)"),
                string.format("White appearance debug: %s → %s",tostring(report.before.appearanceDebugActive),tostring(report.after.appearanceDebugActive)),
                "Scopes (inclusive elapsed, not CPU):"}
            local keys = {}
            for key in pairs(report.scopes) do keys[#keys+1] = key end
            table.sort(keys,function(a,b) return report.scopes[a].maxMs > report.scopes[b].maxMs end)
            for _, key in ipairs(keys) do
                local row = report.scopes[key]
                lines[#lines+1] = string.format("%s: max %.2f / avg %.2f (%d)",key,row.maxMs,row.totalMs/row.calls,row.calls)
            end
            local beforeSockets, afterSockets = report.before.sockets, report.after.sockets
            if beforeSockets and afterSockets then
                lines[#lines+1] = "\nSocket spatial registry (start → end)"
                for _, key in ipairs({"registeredGroups", "registeredSockets", "registeredPrompts",
                    "interactionGroups", "interactionCandidates", "fireplaceGroups", "fireplaceCandidates",
                    "plotGroups", "missingPlotVolumes", "missingPlotOwners"}) do
                    lines[#lines+1] = string.format("%s: %d → %d", key,beforeSockets[key],afterSockets[key])
                end
                for _, key in ipairs({"queries", "emptyQueries", "checkedEnvelopes", "candidates",
                    "reindexes", "bucketChanges", "activations", "deactivations"}) do
                    lines[#lines+1] = string.format("%s: %d", key,afterSockets[key]-beforeSockets[key])
                end
            end
            lines[#lines+1] = "\nScene counts (start → end)"
            local countKeys = {}
            for key in pairs(report.after.counts) do countKeys[#countKeys+1] = key end
            table.sort(countKeys)
            for _, key in ipairs(countKeys) do
                lines[#lines+1] = string.format("%s: %d → %d",key,report.before.counts[key],report.after.counts[key])
            end
            if lod then lines[#lines+1] = "\n" .. reportText(lod)
            else lines[#lines+1] = "\nWorld LOD capture: " .. tostring(lodReason) end
            text.Text = table.concat(lines,"\n")
            print("[game1][PERF][capture] " .. HttpService:JSONEncode(report))
            if lod then print("[game1][LOD][capture] " .. HttpService:JSONEncode(lod)) end
        else
            -- The one-time inventory may be expensive: do it before enabling either capture.
            initial = Snapshot.Read()
            initial.lod = Streamer.PerformanceState()
            if not Probe.Start() then initial = nil; text.Text = "Performance capture unavailable"; return end
            lodRecording, lodReason = Streamer.StartDiagnostics()
            recording = true
            toggle.Text = "Stop capture"
            text.Text = "Recording performance. Close the panel. Stop after a spike. JSON in client Output."
        end
    end)
    Dock.Bind("LD",launcher,panel,350,true,390)
end
return table.freeze(Controller)
