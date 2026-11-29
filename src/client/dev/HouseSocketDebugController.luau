-- Read-only OBB diagnostics. No radius editors, no physical query Parts.
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local Access=require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local SpatialRoot=require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Registry=require(script.Parent.Parent:WaitForChild("world"):WaitForChild("SocketSpatialRegistry"))
local Dock=require(script.Parent:WaitForChild("StudioDebugDock"))
local player=Players.LocalPlayer
local Debug={}
local togglePanel=nil
local started=false
local colors={activation=Color3.fromRGB(50,200,125),use=Color3.fromRGB(65,150,245),aim=Color3.fromRGB(245,190,60)}
local function control(parent,text,width,height)
    local b=Instance.new("TextButton");b.Size=UDim2.fromOffset(width,height);b.Text=text
    b.Font=Enum.Font.GothamMedium;b.TextSize=13;b.TextColor3=Color3.new(1,1,1);b.BackgroundColor3=Color3.fromRGB(40,52,63);b.Parent=parent
    return b
end
local function invoke(name,arg)
    local folder=ReplicatedStorage:FindFirstChild("Game1Remotes")
    local remote=folder and folder:FindFirstChild(name)
    if not remote or not remote:IsA("RemoteFunction") then return {ok=false,error="Debug transport unavailable"} end
    local ok,result=pcall(function() return remote:InvokeServer(arg) end)
    return if ok then result else {ok=false,error=tostring(result)}
end
function Debug.Start()
    if started or not Access.ClientAllowed() then return end
    started=true
    local gui=Instance.new("ScreenGui");gui.Name="Game1HouseSocketDebugGui";gui.ResetOnSpawn=false;gui.Parent=player:WaitForChild("PlayerGui")
    local launcher=control(gui,"HS",44,44)
    local panel=Instance.new("Frame");panel.Size=UDim2.fromOffset(360,320);panel.BackgroundColor3=Color3.fromRGB(21,28,35);panel.Visible=false;panel.Parent=gui
    local layout=Instance.new("UIListLayout");layout.Padding=UDim.new(0,5);layout.Parent=panel
    local padding=Instance.new("UIPadding");padding.PaddingTop=UDim.new(0,8);padding.PaddingLeft=UDim.new(0,8);padding.Parent=panel
    local status=Instance.new("TextLabel");status.Size=UDim2.new(1,-16,0,65);status.BackgroundTransparency=1;status.TextColor3=Color3.new(1,1,1);status.TextSize=13;status.TextWrapped=true;status.Text="Activation · USE · AIM";status.Parent=panel
    local visuals=Instance.new("Folder");visuals.Name="SocketVolumeAdornments";visuals.Parent=gui
    local showVolumes=true
    local function clear() visuals:ClearAllChildren() end
    local function update()
        clear()
        local root=SpatialRoot.Get(player)
        if not root then return end
        local rows=Registry.DebugVolumes(root.Position)
        local awake,asleep=0,0
        for _, row in ipairs(rows) do
            if row.kind=="activation" then if row.active then awake+=1 else asleep+=1 end end
            if not showVolumes then continue end
            local carrier=if row.anchor:IsA("Model") then (row.anchor.PrimaryPart or row.anchor:FindFirstChildWhichIsA("BasePart",true))
                elseif row.anchor:IsA("BasePart") then row.anchor else row.anchor:FindFirstAncestorWhichIsA("BasePart")
            if not carrier then continue end
            local adornment=Instance.new("BoxHandleAdornment")
            adornment.Name=row.kind.."_"..row.id;adornment.Adornee=carrier
            adornment.CFrame=carrier.CFrame:ToObjectSpace(row.frame);adornment.Size=row.size
            adornment.Color3=colors[row.kind];adornment.Transparency=if row.active then .65 else .88
            adornment.AlwaysOnTop=true;adornment.ZIndex=2;adornment.Parent=visuals
        end
        local stats=Registry.Stats()
        status.Text=string.format("Active %d / Sleeping %d · indexed %d\nSockets %d · prompts %d · missing plot %d/%d\nGreen: Activation · Blue: USE · Yellow: AIM",awake,asleep,stats.registeredGroups,stats.registeredSockets,stats.registeredPrompts,stats.missingPlotOwners,stats.missingPlotVolumes)
    end
    control(panel,"Toggle volume display",260,30).Activated:Connect(function() showVolumes=not showVolumes;update() end)
    local key=control(panel,"Test key · toggle",260,30)
    key.Activated:Connect(function()
        local result=invoke("SetTestHouseKeyOwned",player:GetAttribute("Game1HouseTestKeyOwned")==false)
        key.Text=if result.ok then "Test key · "..(result.owned and "owned" or "missing") else tostring(result.error)
    end)
    for floor=1,3 do
        control(panel,"Teleport · floor "..floor,260,27).Activated:Connect(function()
            local result=invoke("TeleportTestHouseSpawn",string.format("house_floor_%02d_spawn_socket",floor))
            if not result.ok then status.Text=tostring(result.error) end
        end)
    end
    local playerGui=gui.Parent
    local openAttribute="Game1DebugPanelOpen"
    local function syncPanel()
        panel.Visible=playerGui:GetAttribute(openAttribute)=="HS"
        if panel.Visible then update() else clear() end
    end
    togglePanel=function()
        playerGui:SetAttribute(openAttribute,if panel.Visible then "" else "HS")
    end
    playerGui:GetAttributeChangedSignal(openAttribute):Connect(syncPanel)
    syncPanel()
    launcher.Activated:Connect(togglePanel)
    Dock.Bind("HS",launcher,panel,360)
    local elapsed=0
    RunService.Heartbeat:Connect(function(dt)
        if not panel.Visible then return end
        elapsed+=dt;if elapsed>=.25 then elapsed=0;update() end
    end)
end
function Debug.AttachLauncher(body,y)
    if not Access.ClientAllowed() then return end
    local b=control(body,"SOCKET VOLUMES",288,32);b.Position=UDim2.fromOffset(0,y)
    b.Activated:Connect(function() if togglePanel then togglePanel() end end)
end
return table.freeze(Debug)
