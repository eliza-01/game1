local Geometry = require(script.Parent.QuestRouteGeometry)
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local Http = game:GetService("HttpService")
local Editor = {}

local function xyz(point)
    return {point.X, point.Y, point.Z}
end

function Editor.new(plugin, toolbar, bridgeUrl, bridgeToken, agentUrl, agentToken)
    local dock = plugin:CreateDockWidgetPluginGui("Game1QuestRouteEditor",
        DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 300, 240, 260, 200))
    dock.Title = "game1 · Quest Route"
    local toggle = toolbar:CreateButton("Game1QuestRoutes", "Edit the route opened in Quests & Dialogs", "", "Quest Route")
    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromScale(1,1)
    panel.BackgroundColor3 = Color3.fromRGB(26,31,39)
    panel.Parent = dock
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0,5)
    layout.Parent = panel
    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1,0,0,64)
    status.BackgroundTransparency = 1
    status.TextColor3 = Color3.fromRGB(224,234,244)
    status.TextWrapped = true
    status.Text = "Open a route from Quests & Dialogs."
    status.Parent = panel
    local mouse = plugin:GetMouse()
    local draft, preview
    local drawing, saving = false,false
    local function clear()
        if preview then preview:Destroy(); preview=nil end
    end
    local function pause()
        if drawing then drawing=false; plugin:Deactivate() end
    end
    local function clearSegment(a,b)
        local delta = b-a
        if delta.Magnitude < 0.001 then return true end
        local params = RaycastParams.new()
        params.RespectCanCollide = true
        params.FilterType = Enum.RaycastFilterType.Exclude
        local ignored = {}
        for _, name in ipairs({"NPCs","Monsters"}) do
            local folder=Workspace:FindFirstChild(name)
            if folder then table.insert(ignored,folder) end
        end
        params.FilterDescendantsInstances = ignored
        return Workspace:Spherecast(a + Vector3.yAxis * 0.65,0.32,delta,params) == nil
    end
    local function redraw()
        clear()
        if not draft or not dock.Enabled or RunService:IsRunning() then return end
        preview = Instance.new("Folder")
        preview.Name = "Game1QuestRoutePreview"
        preview.Archivable = false
        preview.Parent = Workspace
        local function marker(frame,size,color)
            local part = Instance.new("Part")
            part.Archivable = false
            part.Anchored = true
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            part.CastShadow = false
            part.Material = Enum.Material.Neon
            part.Color = color
            part.CFrame,part.Size = frame,size
            part.Parent = preview
        end
        local path = Geometry.Round(draft.points,clearSegment)
        for _, point in ipairs(draft.points) do
            marker(CFrame.new(point),Vector3.one*0.55,Color3.fromRGB(255,209,111))
        end
        for i=2,#path do
            local a,b=path[i-1],path[i]
            local delta=b-a
            if delta.Magnitude < .001 then continue end
            local up = if math.abs(delta.Unit.Y)>.99 then Vector3.xAxis else Vector3.yAxis
            local color = if clearSegment(a,b) then Color3.fromRGB(100,235,141) else Color3.fromRGB(245,95,95)
            marker(CFrame.lookAt((a+b)/2,b,up),Vector3.new(.18,.18,delta.Magnitude),color)
        end
        status.Text = string.format("%s · %d points\n%s",draft.quest,#draft.points,
            if drawing then "Click the ground to add a point." else "Drawing paused.")
    end
    local function resume()
        assert(draft and not RunService:IsRunning(),"Open a route in Studio Edit first.")
        drawing=true
        plugin:Activate(true)
        redraw()
    end
    local function button(text, callback)
        local item=Instance.new("TextButton")
        item.Size=UDim2.new(1,0,0,28)
        item.Text=text
        item.TextColor3=Color3.fromRGB(236,243,250)
        item.BackgroundColor3=Color3.fromRGB(44,56,68)
        item.Parent=panel
        item.Activated:Connect(function()
            if saving then return end
            local ok,reason=pcall(callback)
            if not ok then status.Text=tostring(reason) end
        end)
    end
    button("Resume drawing",resume)
    button("Undo last point",function() if draft then table.remove(draft.points); redraw() end end)
    button("Clear draft",function() if draft then table.clear(draft.points); redraw() end end)
    button("Save route",function()
        assert(draft and not RunService:IsRunning(),"Studio Edit required.")
        assert(#draft.points ~= 1,"Add a second point or clear the draft to use the direct route.")
        local points,path={},{}
        for _,p in ipairs(draft.points) do table.insert(points,xyz(p)) end
        local rounded=Geometry.Round(draft.points,clearSegment)
        for i,p in ipairs(rounded) do
            assert(i == 1 or clearSegment(rounded[i-1],p),"Route crosses an obstacle. Fix the red sections.")
            table.insert(path,xyz(p))
        end
        pause()
        saving=true
        local ok,response=pcall(Http.RequestAsync,Http,{
            Url=agentUrl.."/api/quest-dialogs/route/save",Method="POST",
            Headers={["X-Control-Token"]=agentToken,["Content-Type"]="application/json"},
            Body=Http:JSONEncode({quest=draft.quest,revision=draft.revision,points=points,path=path}),
        })
        saving=false
        assert(ok and response.Success, if ok then response.Body else tostring(response))
        draft=nil
        clear()
        status.Text="Saved. Start a new Play session to use the route."
    end)
    button("Cancel",function() pause(); draft=nil; clear(); status.Text="Draft discarded." end)
    mouse.Button1Down:Connect(function()
        if saving or not draft or not drawing or not dock.Enabled or RunService:IsRunning() or not mouse.Target then return end
        if #draft.points >= 96 then status.Text="Route limit: 96 points."; return end
        local point=mouse.Hit.Position+Vector3.yAxis*.65
        local previous=draft.points[#draft.points]
        if not previous or (point-previous).Magnitude>.1 then table.insert(draft.points,point); redraw() end
    end)
    plugin.Deactivation:Connect(function() drawing=false end)
    toggle.Click:Connect(function() dock.Enabled=not dock.Enabled end)
    dock:GetPropertyChangedSignal("Enabled"):Connect(function()
        if dock.Enabled then redraw() else pause(); clear() end
    end)
    plugin.Unloading:Connect(function() pause(); clear() end)
    return function(command)
        local ok,errorMessage=pcall(function()
            assert(command.project=="game1" and command.schemaVersion==1 and not RunService:IsRunning(),"Studio Edit required.")
            assert(not draft and not saving,"Save or cancel the current route draft first.")
            draft={quest=command.quest,revision=command.revision,points={}}
            for _,p in ipairs(command.points) do table.insert(draft.points,Vector3.new(table.unpack(p))) end
            dock.Enabled=true
            resume()
        end)
        local reply={project=command.project,command=command.command,schemaVersion=command.schemaVersion,
            operationId=command.operationId,quest=command.quest,revision=command.revision,
            opened=ok,error=if ok then nil else tostring(errorMessage)}
        local response=Http:RequestAsync({Url=bridgeUrl.."/quest-route-open-result",Method="POST",
            Headers={["X-Game1-Token"]=bridgeToken,["Content-Type"]="application/json"},Body=Http:JSONEncode(reply)})
        if not response.Success then warn("[game1] Quest route bridge: "..response.Body) end
    end
end

return Editor
