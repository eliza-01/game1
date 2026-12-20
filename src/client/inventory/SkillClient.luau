-- Server-confirmed skill state; presentation and input remain owned by inventory.
local Workspace = game:GetService("Workspace")
local Client = {}

function Client.Create(remotes, changed)
    local request, event, snapshot
    local alive, version = true, 0
    local state = {ready=false, skills={}, cooldowns={}}
    local connection, childAdded, childRemoved
    local pending = false
    local requestGeneration = 0
    local function update()
        if alive then changed(state) end
    end
    local refresh
    refresh = function()
        if pending then return end
        if not snapshot or not snapshot:IsA("RemoteFunction") then state.ready=false; update(); return end
        pending = true
        requestGeneration += 1
        local generation = requestGeneration
        local before = version
        local finished = false
        task.delay(8,function()
            if finished or not alive or generation~=requestGeneration then return end
            finished=true; pending=false; state.ready=false; update()
        end)
        task.spawn(function()
            local ok, value = pcall(snapshot.InvokeServer,snapshot)
            if finished or generation~=requestGeneration then return end
            finished=true; pending=false
            if not alive then return end
            if version ~= before then refresh(); return end
            if not request or not request:IsA("RemoteEvent") or not connection
                or not ok or type(value) ~= "table" or value.ready ~= true
                or type(value.skills) ~= "table" or type(value.cooldowns) ~= "table" then
                state.ready=false
                if ok and type(value)=="table" and value.error=="busy" then
                    task.delay(.3,function() if alive and not state.ready then refresh() end end)
                end
            else
                state=value
            end
            update()
        end)
    end
    local function onEvent(packet)
            if type(packet) ~= "table" or type(packet.skillId) ~= "string" then return end
            version += 1
            if packet.status == "started" then
                state.active={skillId=packet.skillId,destination=packet.destination,serial=packet.serial,endsAt=packet.endsAt}
                state.reason=nil
            elseif packet.status == "resolved" or packet.status == "failed" then
                if state.active and state.active.serial == packet.serial then state.active=nil end
                if type(packet.cooldownEndsAt)=="number" then state.cooldowns[packet.skillId]=packet.cooldownEndsAt end
                state.reason=packet.reason
            end
            update()
    end
    local function discover()
        requestGeneration += 1
        pending=false
        request = remotes:FindFirstChild("SkillRequest")
        snapshot = remotes:FindFirstChild("SkillSnapshot")
        local nextEvent = remotes:FindFirstChild("SkillState")
        if nextEvent ~= event then
            if connection then connection:Disconnect(); connection=nil end
            event=nextEvent
            if event and event:IsA("RemoteEvent") then connection=event.OnClientEvent:Connect(onEvent) end
        end
        version += 1
        state.ready=false
        update()
        if request and snapshot and connection then refresh() end
    end
    childAdded=remotes.ChildAdded:Connect(function(child)
        if child.Name=="SkillRequest" or child.Name=="SkillSnapshot" or child.Name=="SkillState" then discover() end
    end)
    childRemoved=remotes.ChildRemoved:Connect(function(child)
        if child.Name=="SkillRequest" or child.Name=="SkillSnapshot" or child.Name=="SkillState" then discover() end
    end)
    discover()
    return {
        State=function() return state end,
        Refresh=refresh,
        Cast=function(id,destination)
            if not state.ready or not request or not request:IsA("RemoteEvent") then return false end
            request:FireServer(id,destination)
            return true
        end,
        Remaining=function(id) return math.max(0,(state.cooldowns[id] or 0)-Workspace:GetServerTimeNow()) end,
        Destroy=function() alive=false; if connection then connection:Disconnect() end;childAdded:Disconnect();childRemoved:Disconnect() end,
    }
end
return table.freeze(Client)
