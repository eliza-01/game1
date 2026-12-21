-- Opens one campfire surface. Mutations use the exact socket and optional canonical recipe, never item amounts.
local Players=game:GetService("Players")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local RunService=game:GetService("RunService")
local Workspace=game:GetService("Workspace")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local SpatialRoot=require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Registry=require(script.Parent:WaitForChild("SocketSpatialRegistry"))
local View=require(script.Parent:WaitForChild("CampfireCookingView"))
local Modal=require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcModal"))

local Controller={}
local localPlayer=Players.LocalPlayer
local active=nil
local STATES={ready=true,cooking=true,meal_ready=true,cold=true,paused=true}
local CHECK_INTERVAL=.20
local REFRESH_DELAY=.20 -- coalesce stock/queue replication outside the server inspect rate limit

local function reachable(session)
    local socket=session.socket
    if localPlayer.Character~=session.character or not socket:IsDescendantOf(Workspace) then return false end
    local life=session.character:GetAttribute("LifeState")
    if life~=nil and life~="Alive" then return false end
    local entry=Registry.Get(socket)
    local root=SpatialRoot.Get(localPlayer)
    return entry~=nil and root~=nil and Registry.Use(entry,root.Position)
end

local function int(value,minimum)
    return type(value)=="number" and value>=minimum and value<math.huge and value%1==0
end

local function normalizeItem(value,ingredient)
    if type(value)~="table" or not int(value.itemId,1) or not int(value.count,1) then return nil end
    if ingredient and not int(value.owned,0) then return nil end
    return {
        itemId=value.itemId,count=value.count,owned=value.owned,
        name=if type(value.name)=="string" then value.name else nil,
        nameKey=if type(value.nameKey)=="string" then value.nameKey else nil,
        iconKey=if type(value.iconKey)=="string" then value.iconKey else nil,
    }
end

local function seconds(value)
    return type(value)=="number" and value>=0 and value<math.huge
end

local function queued(raw)
    if type(raw)~="table" or not int(raw.total,1) or not int(raw.completed,0)
        or raw.completed>raw.total or not int(raw.ready,0) or raw.ready>raw.completed
        or not seconds(raw.unitSeconds) or raw.unitSeconds==0 or not seconds(raw.remainingSeconds) then return nil end
    return {
        total=raw.total,completed=raw.completed,ready=raw.ready,unitSeconds=raw.unitSeconds,
        remainingSeconds=math.min(raw.remainingSeconds,raw.unitSeconds),
        activeEndsAt=if raw.completed<raw.total and seconds(raw.activeEndsAt) and raw.activeEndsAt>0 then raw.activeEndsAt else nil,
    }
end

local function project(recipes,queue)
    local rows, byId={}, {}
    if type(recipes)~="table" then return rows,byId end
    local groups=if type(queue)=="table" and type(queue.byRecipe)=="table" then queue.byRecipe else {}
    for i, recipe in ipairs(recipes) do
        if i>64 then break end
        if type(recipe)~="table" or type(recipe.id)~="string" or recipe.id=="" or #recipe.id>128 or byId[recipe.id] then continue end
        local output=normalizeItem(recipe.result,false)
        local requirements=recipe.ingredients
        if not output or type(requirements)~="table" or #requirements==0 or #requirements>24 then continue end
        local inputs,missing={},false
        for _,raw in ipairs(requirements) do
            local item=normalizeItem(raw,true)
            if not item then break end
            missing=missing or item.owned<item.count
            table.insert(inputs,item)
        end
        if #inputs~=#requirements then continue end
        local row={id=recipe.id,result=output,ingredients=inputs,missing=missing,queue=queued(groups[recipe.id])}
        table.insert(rows,row)
        byId[recipe.id]=row
    end
    return rows,byId
end

local function anyReady(rows)
    for _,row in pairs(rows) do
        if row.queue and row.queue.ready>0 then return true end
    end
    return false
end

local function isCurrent(session)
    return active==session and session.view.Gui.Parent~=nil
end

local request
local function queueRefresh(session)
    if not isCurrent(session) or session.refreshScheduled then return end
    if session.pending then session.refreshNeeded=true;return end
    session.refreshScheduled=true
    task.delay(REFRESH_DELAY,function()
        session.refreshScheduled=false
        if not isCurrent(session) then return end
        if session.pending then session.refreshNeeded=true else request(session,"inspect") end
    end)
end

request=function(session,action,id)
    if not isCurrent(session) or session.pending then return end
    if not reachable(session) then session.view.Gui:Destroy();return end
    local row=session.byId[id]
    if action~="inspect" then
        if not session.actionable then return end
        if action=="collect_all" then
            if not anyReady(session.byId) then return end
        elseif not row then return
        elseif action=="cook" then
            if not session.canCook or row.missing then return end
        elseif action=="prioritize" then
            local q=row.queue
            if not session.canCook or not q or q.completed>=q.total or q.activeEndsAt then return end
        elseif action=="collect" then
            if not row.queue or row.queue.ready==0 then return end
        else
            return
        end
    end
    session.pending=true
    session.view.Set(nil,session.canCook,if action=="inspect" then "loading" else "working",true,false,false,false)
    task.spawn(function()
        local remotes=ReplicatedStorage:FindFirstChild("Game1Remotes") or ReplicatedStorage:WaitForChild("Game1Remotes",5)
        local remote=remotes and (remotes:FindFirstChild("CampfireCookingRequest") or remotes:WaitForChild("CampfireCookingRequest",5))
        if not isCurrent(session) then return end
        if not reachable(session) then session.view.Gui:Destroy();return end
        local ok,result=false,nil
        if remote and remote:IsA("RemoteFunction") then
            ok,result=pcall(function()
                if action=="inspect" or action=="collect_all" then return remote:InvokeServer(action,session.socket) end
                return remote:InvokeServer(action,session.socket,id)
            end)
        end
        if not isCurrent(session) then return end
        session.pending=false
        if not reachable(session) then session.view.Gui:Destroy();return end

        local rows,failed,notice=nil,true,"connection"
        session.canCook,session.actionable=false,false
        if ok and type(result)=="table" then
            local hasState=STATES[result.state]==true
            local queue=result.queue
            if hasState and type(result.recipes)=="table" and type(result.canCook)=="boolean"
                and type(queue)=="table" and type(queue.byRecipe)=="table" and int(queue.revision,0) then
                rows, session.byId=project(result.recipes,queue)
                session.canCook=result.canCook
                session.actionable=true
            end
            failed=result.ok~=true or not rows
            notice=if failed then (if type(result.error)=="string" then result.error else "temporarily_unavailable")
                elseif action=="cook" then "queued"
                elseif action=="prioritize" then "prioritized"
                elseif action=="collect" or action=="collect_all" then "collected"
                elseif #rows==0 then "empty" else result.state
            if result.error=="not_ready" then
                if not rows then notice="refresh_required"
                elseif action=="collect" or action=="collect_all" then notice="not_complete"
                elseif action=="prioritize" and result.canCook then notice="not_queued" end
            end
            if result.error=="out_of_range" or result.error=="invalid_source" or result.error=="not_owner" then
                session.canCook,session.actionable=false,false
            end
        end
        session.view.Set(rows,session.canCook,notice,false,failed,true,session.actionable)
        session.view.Tick(Workspace:GetServerTimeNow())
        if session.refreshNeeded then
            session.refreshNeeded=false
            -- Keep an ambiguous cook failure visible until the player's next
            -- explicit Refresh instead of implying it did not commit.
            if not failed then queueRefresh(session) end
        end
    end)
end

function Controller.Open(socket)
    if typeof(socket)~="Instance" or not socket:IsA("Attachment")
        or type(socket:GetAttribute("Game1FireplaceFuelState"))~="string" then return false end
    if active and active.socket==socket and isCurrent(active) then return true end
    local character=localPlayer.Character
    local playerGui=localPlayer:FindFirstChildOfClass("PlayerGui")
    if not character or not playerGui then return false end
    local session={socket=socket,character=character,byId={}}
    if not reachable(session) then return false end
    local function close()
        if isCurrent(session) then session.view.Gui:Destroy() end
    end
    local view=View.Create(playerGui,{
        Close=close,Refresh=function() request(session,"inspect") end,
        Cook=function(id) request(session,"cook",id) end,
        Prioritize=function(id) request(session,"prioritize",id) end,
        Collect=function(id) request(session,"collect",id) end,
        CollectAll=function() request(session,"collect_all") end,
    })
    session.view=view
    active=session
    Modal.Show(view.Gui)
    view.Mount()
    local connections={}
    local elapsed=0
    table.insert(connections,RunService.Heartbeat:Connect(function(dt)
        elapsed+=dt
        if elapsed<CHECK_INTERVAL then return end
        elapsed=0
        if not isCurrent(session) then return end
        if not reachable(session) then close();return end
        view.Tick(Workspace:GetServerTimeNow())
    end))
    table.insert(connections,socket.AncestryChanged:Connect(function()
        if not socket:IsDescendantOf(Workspace) then close() end
    end))
    for _,attribute in ipairs({"Game1FireplaceQueueRevision","Game1FireplaceFuelState"}) do
        table.insert(connections,socket:GetAttributeChangedSignal(attribute):Connect(function() queueRefresh(session) end))
    end
    local remotes=ReplicatedStorage:FindFirstChild("Game1Remotes")
    local stock=remotes and remotes:FindFirstChild("ItemInventoryChanged")
    if stock and stock:IsA("RemoteEvent") then
        table.insert(connections,stock.OnClientEvent:Connect(function(update)
            if type(update)~="table" or update.full~=true then queueRefresh(session) end
        end))
    end
    view.Gui.Destroying:Once(function()
        if active==session then active=nil end
        for _,connection in ipairs(connections) do connection:Disconnect() end
    end)
    request(session,"inspect")
    return true
end

return table.freeze(Controller)

