-- Manual bounded capture. Reuse M656/M624 instead of installing another profiler.
local Workspace=game:GetService("Workspace")
local Players=game:GetService("Players")
local Input=game:GetService("UserInputService")
local Logs=game:GetService("LogService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Dev=Shared:WaitForChild("dev")
local Protocol=require(Dev:WaitForChild("RuntimeAcceptanceProtocol"))
local Buffer=require(Dev:WaitForChild("AcceptanceLogBuffer"))
local Probe=require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Snapshot=require(script.Parent:WaitForChild("PerformanceSnapshot"))
local Streamer=require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LocationWorldStreamer"))
local Icons=require(script.Parent.Parent:WaitForChild("HudIcons"))
local Capture={}
local active
local function boundary()
    local value=Snapshot.Read()
    value.lod=Streamer.PerformanceState()
    value.gameplayAtlas=Icons.AtlasStatus()
    value.touch=Input.TouchEnabled
    value.keyboard=Input.KeyboardEnabled
    local ok, quality=pcall(function() return tostring(UserSettings():GetService("UserGameSettings").SavedQualityLevel) end)
    if ok then value.savedGraphicsQuality=quality end
    local root=Players.LocalPlayer.Character and Players.LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if root then value.position={x=root.Position.X,y=root.Position.Y,z=root.Position.Z} end
    return value
end
local function proxyKind(node)
    if node.Name=="__Game1AttackUpperBodyProxy" then return "player" end
    if node.Name=="__game1ActorLocomotionSampler" then return "actor" end
end
-- Only release the capture we acquired, never an existing LD capture.
local function cleanup(c)
    for _, connection in ipairs(c.connections) do connection:Disconnect() end
    local perf=Probe.Finish()
    local lod, lodError
    if c.lod then
        local ok,result=pcall(Streamer.FinishDiagnostics)
        if ok then lod=result else lodError=tostring(result) end
    end
    return perf,lod,lodError
end
function Capture.Start(caseId)
    if active or Probe.IsCapturing() then return false,"Finish existing LD capture first" end
    local before=boundary()
    local state={schema=Protocol.Schema,caseId=caseId,before=before,logs=Buffer.New(),
        proxies={player={initial=0,current=0,created=0,peak=0},actor={initial=0,current=0,created=0,peak=0}}}
    local c={state=state,connections={}}
    if not Probe.Start() then return false,"Performance probe unavailable" end
    active=c
    local ok,err=pcall(function()
        c.lod,c.lodReason=Streamer.StartDiagnostics()
        local function add(node,initial)
            local kind=proxyKind(node)
            if not kind then return end
            local row=state.proxies[kind]
            row.current+=1
            row.peak=math.max(row.peak,row.current)
            if initial then row.initial+=1 else row.created+=1 end
        end
        for _, node in ipairs(Workspace:GetChildren()) do add(node,true) end
        local con=c.connections
        con[1]=Workspace.ChildAdded:Connect(function(node) add(node,false) end)
        con[2]=Workspace.ChildRemoved:Connect(function(node)
            local kind=proxyKind(node)
            if kind then local row=state.proxies[kind]; row.current=math.max(0,row.current-1) end
        end)
        con[3]=Logs.MessageOut:Connect(function(message,kind)
            Buffer.Add(state.logs,message,kind.Name,Workspace:GetServerTimeNow())
        end)
        state.startedAt=Workspace:GetServerTimeNow()
    end)
    if not ok then
        active=nil
        cleanup(c)
        return false,tostring(err)
    end
    return true,state.startedAt
end
function Capture.Finish()
    local c=active
    if not c then return nil end
    active=nil
    local state=c.state
    state.endedAt=Workspace:GetServerTimeNow()
    state.performance,state.lod,state.lodError=cleanup(c)
    state.lodUnavailable=c.lodReason
    state.after=boundary()
    return state
end
return table.freeze(Capture)
