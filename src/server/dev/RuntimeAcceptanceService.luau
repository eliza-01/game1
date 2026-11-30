-- Separate DEV telemetry store; never reads/writes character profiles or game state.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Http = game:GetService("HttpService")
local Logs = game:GetService("LogService")
local Stats = game:GetService("Stats")
local DataStores = game:GetService("DataStoreService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Dev = Shared:WaitForChild("dev")
local Protocol = require(Dev:WaitForChild("RuntimeAcceptanceProtocol"))
local Buffer = require(Dev:WaitForChild("AcceptanceLogBuffer"))
local Debug = require(Dev:WaitForChild("PublishedDebugAccess"))
local RuntimeVersion = require(Shared:WaitForChild("RuntimeVersion"))
local Service = {}
local sessions, started = {}, false
local activeCount = 0
local function now() return workspace:GetServerTimeNow() end
local function snapshot(player)
    local result = {players=#Players:GetPlayers()}
    local ok, value = pcall(Stats.GetTotalMemoryUsageMb, Stats)
    if ok and type(value)=="number" and value==value and math.abs(value)<math.huge then result.memoryMb=value end
    ok, value = pcall(player.GetNetworkPing,player)
    if ok and type(value)=="number" and value==value and math.abs(value)<math.huge then result.pingSeconds=value end
    return result
end
local function closeCapture(s, player)
    local capture = s.capture
    if not capture then return end
    s.capture = nil
    capture.log:Disconnect(); capture.frame:Disconnect()
    activeCount -= 1
    capture.data.endedAt = now()
    capture.data.after = snapshot(player)
    return capture.data
end
local function failure(message) return {ok=false,error=message} end
local function startCase(s, player, caseId)
    local index = #s.report.cases+1
    local case = Protocol.Cases[index]
    if not case or case.id ~= caseId or s.pending then return failure("Invalid case order or pending save") end
    if s.capture then return {ok=true,code=s.report.code,index=index} end -- lost begin response
    if activeCount >= 4 then return failure("Capture capacity busy") end
    if os.clock()-(s.lastStart or -math.huge)<1 then return failure("Retry shortly") end
    s.lastStart=os.clock()
    local data = {startedAt=now(),before=snapshot(player),logs=Buffer.New(),heartbeat={count=0,sumMs=0,maxMs=0,over50Ms=0}}
    local capture = {data=data}
    s.capture = capture
    activeCount += 1
    capture.log = Logs.MessageOut:Connect(function(message,kind)
        Buffer.Add(data.logs,message,kind.Name,now())
    end)
    capture.frame = RunService.Heartbeat:Connect(function(dt)
        local h=data.heartbeat
        local ms=dt*1000
        h.count+=1; h.sumMs+=ms; h.maxMs=math.max(h.maxMs,ms)
        if ms>50 then h.over50Ms+=1 end
    end)
    task.delay(Protocol.MaxCaptureSeconds+30,function()
        if sessions[player]==s and s.capture==capture then closeCapture(s,player) end
    end)
    return {ok=true,code=s.report.code,index=index}
end
local function persist(s)
    if not s.pending then return failure("Nothing to save") end
    if s.saving then return failure("Save in progress") end
    if os.clock()-(s.lastSave or -math.huge)<3 then return failure("Retry save in 3 s") end
    s.lastSave=os.clock(); s.saving=true
    local ok, err=pcall(function()
        if RunService:IsStudio() then
            print("[M705][qa-studio] " .. Http:JSONEncode(s.pending))
        else
            DataStores:GetDataStore(Protocol.Store):SetAsync(s.report.key,s.report)
        end
    end)
    s.saving=false
    if not ok then
        warn("[M705][qa] save failed: " .. tostring(err))
        return failure("Cloud save failed; press Retry (do not leave)")
    end
    s.pending=nil
    return {ok=true,code=s.report.code,index=#s.report.cases+1,stored=not RunService:IsStudio()}
end
local function finishCase(s, player, caseId, verdict, payload)
    -- A repeated finish after a lost response must not write a second case.
    if s.pending then
        if s.pending.id==caseId then return persist(s) end
        return failure("Retry pending save")
    end
    local previous=s.report.cases[#s.report.cases]
    if previous and previous.id==caseId then
        return {ok=true,code=s.report.code,index=#s.report.cases+1,stored=not RunService:IsStudio()}
    end
    local case=Protocol.Cases[#s.report.cases+1]
    if not case or case.id~=caseId then return failure("Invalid case order") end
    if not s.capture then return {ok=false,repeatCase=true,error="Capture expired; repeat case"} end
    if not Protocol.ValidVerdict(verdict) or type(payload)~="string" or #payload>Protocol.MaxClientBytes then
        closeCapture(s,player); return {ok=false,repeatCase=true,error="Invalid capture payload; repeat case"}
    end
    local ok, report=pcall(Http.JSONDecode,Http,payload)
    if not ok or type(report)~="table" or report.schema~=Protocol.Schema or report.caseId~=caseId then
        closeCapture(s,player); return {ok=false,repeatCase=true,error="Invalid capture schema; repeat case"}
    end
    local server=closeCapture(s,player)
    local row={id=caseId,verdict=verdict,client=report,server=server}
    local encodedOk, encoded=pcall(Http.JSONEncode,Http,row)
    if not encodedOk or #encoded>Protocol.MaxCaseBytes then return {ok=false,repeatCase=true,error="Capture exceeds size budget; repeat case"} end
    s.report.cases[#s.report.cases+1]=row
    s.pending=row
    return persist(s)
end
function Service.Start()
    if started or not Debug.ServerEnabled() then return end
    started=true
    local remote=Instance.new("RemoteFunction")
    remote.Name="Game1RuntimeAcceptance"
    remote.OnServerInvoke=function(player,action,a,b,c)
        if not Debug.ServerAllowed(player) then return failure("Published debug controls disabled") end
        if type(action)~="string" then return failure("Invalid request") end
        local s=sessions[player]
        if action=="status" then
            return {ok=true,index=s and (#s.report.cases+(s.pending and 0 or 1)) or 1,code=s and s.report.code or nil, pending=s and s.pending~=nil or false}
        end
        if action=="begin" then
            if not s then
                local key=Http:GenerateGUID(false):gsub("-", "")
                local code=tostring(game.GameId)..":"..key
                s={report={schema=Protocol.Schema,qaBuild="M706",key=key,code=code,universeId=game.GameId,placeId=game.PlaceId,placeVersion=game.PlaceVersion,
                    jobId=game.JobId,runtimeVersion=RuntimeVersion.Version,startedAt=now(),cases={}}}
                sessions[player]=s
            end
            return startCase(s,player,a)
        elseif not s then return failure("No capture") end
        if action=="finish" then return finishCase(s,player,a,b,c) end
        if action=="retry" then return persist(s) end
        if action=="cancel" and not s.pending then closeCapture(s,player); return {ok=true} end
        return failure("Unknown request")
    end
    Players.PlayerRemoving:Connect(function(player)
        local s=sessions[player]
        if s then closeCapture(s,player); sessions[player]=nil end
    end)
    remote.Parent=ReplicatedStorage
end
return table.freeze(Service)
