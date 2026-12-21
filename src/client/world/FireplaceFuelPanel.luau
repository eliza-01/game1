-- One embedded fuel surface for the visible exact campfire/house fireplace.
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local player=game:GetService("Players").LocalPlayer
local Workspace=game:GetService("Workspace")
local FuelView=require(script.Parent:WaitForChild("FireplaceFuelView"))
local FuelPanel={Height=FuelView.Height}

local function finite(value)
    return type(value)=="number" and value>=0 and value<math.huge
end

local function whole(value)
    return finite(value) and value%1==0
end

local function project(value)
    if type(value)~="table" or not whole(value.available) or not whole(value.recommended)
        or not finite(value.remainingSeconds) or not finite(value.syncedAt)
        or not finite(value.secondsPerWood) or value.secondsPerWood<=0
        or type(value.canAdd)~="boolean" or type(value.burning)~="boolean" then return nil end
    return {
        available=value.available,recommended=math.min(value.available,value.recommended),
        remainingSeconds=value.remainingSeconds,syncedAt=value.syncedAt,
        secondsPerWood=value.secondsPerWood,burning=value.burning,canAdd=value.canAdd,
    }
end

function FuelPanel.Create(parent,canUse)
    local active
    local view

    local function valid(session)
        return session~=nil and active==session and player.Character==session.character and canUse(session.socket)
    end

    local function close()
        local session=active
        if not session then return end
        active=nil
        for _, connection in ipairs(session.connections) do connection:Disconnect() end
        view.Hide()
    end

    local request
    local function refresh(session)
        if not valid(session) or session.refreshScheduled then return end
        if session.pending then session.dirty=true;return end
        session.refreshScheduled=true
        task.delay(.20,function()
            session.refreshScheduled=false
            if not valid(session) then return end
            if session.pending then session.dirty=true else request(session,"inspect_fuel",nil,true) end
        end)
    end

    request=function(session,operation,amount,background)
        if not valid(session) or session.pending then return end
        if operation=="add_fuel" then
            local data=session.data
            if not data or not data.canAdd or data.available<1 then return end
            if amount~="all" and (not whole(amount) or amount<1 or amount>data.available) then return end
        end
        session.pending=true
        view.Render(nil,"pending",if operation=="add_fuel" then "adding" else "loading",false)
        task.spawn(function()
            local folder=ReplicatedStorage:FindFirstChild("Game1Remotes") or ReplicatedStorage:WaitForChild("Game1Remotes",5)
            local remote=folder and (folder:FindFirstChild("CampfireCookingRequest") or folder:WaitForChild("CampfireCookingRequest",5))
            if not valid(session) then if active==session then close() end;return end
            local ok,result=false,nil
            if remote and remote:IsA("RemoteFunction") then
                ok,result=pcall(function()
                    if operation=="add_fuel" then return remote:InvokeServer(operation,session.socket,amount) end
                    return remote:InvokeServer(operation,session.socket)
                end)
            end
            if not valid(session) then if active==session then close() end;return end
            session.pending=false
            local data=if ok and type(result)=="table" then project(result.fuel) else nil
            local success=data~=nil and result.ok==true
            local errorKey=if not ok or type(result)~="table" then "connection"
                elseif type(result.error)=="string" then result.error else "temporarily_unavailable"
            local first=session.data==nil
            local preserveNotice=background and success and session.notice=="success"
            session.data=data
            session.notice=if success then (if operation=="add_fuel" or preserveNotice then "success" else nil) else errorKey
            local resetQuantity=first or success and operation=="add_fuel" and amount=="all"
            view.Render(data,if data then "ready" else "recovery",session.notice,resetQuantity)
            view.Tick(0,Workspace:GetServerTimeNow())
            if session.dirty then
                session.dirty=false
                if success then refresh(session) end
            end
        end)
    end

    view=FuelView.Create(parent,{
        Valid=function() return valid(active) end,
        Back=close,
        Add=function(qty) request(active,"add_fuel",qty,false) end,
        Refresh=function() request(active,"inspect_fuel",nil,false) end,
    })
    view.Node.Destroying:Once(close)

    return {
        Height=FuelView.Height,
        Open=function(socket)
            if not player.Character or not canUse(socket) then return false end
            if active and active.socket==socket then return true end
            close()
            local session={socket=socket,character=player.Character,connections={}}
            active=session
            view.Show()
            table.insert(session.connections,player.CharacterRemoving:Connect(function(avatar)
                if avatar==session.character and active==session then close() end
            end))
            for _,attribute in ipairs({"Game1FireplaceFuelState","Game1FireplaceFuelEndsAt","Game1FireplaceQueueRevision"}) do
                table.insert(session.connections,socket:GetAttributeChangedSignal(attribute):Connect(function() refresh(session) end))
            end
            local folder=ReplicatedStorage:FindFirstChild("Game1Remotes")
            local changed=folder and folder:FindFirstChild("ItemInventoryChanged")
            if changed and changed:IsA("RemoteEvent") then
                table.insert(session.connections,changed.OnClientEvent:Connect(function(update)
                    if type(update)~="table" or update.full~=true then refresh(session) end
                end))
            end
            request(session,"inspect_fuel",nil,false)
            return true
        end,
        Close=close,
        Step=function(socket,dt,now)
            if not active then return false end
            if active.socket~=socket or not valid(active) then close();return false end
            view.Tick(dt,now)
            return true
        end,
    }
end

return table.freeze(FuelPanel)
