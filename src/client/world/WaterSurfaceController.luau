-- Tagged authored surfaces; no Workspace-wide scans or server animation.
local Controller = {}
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("world")
local Profile = require(Shared.WaterProfile)
local Renderer = require(Shared.WaterSurfaceRenderer)
local groups, registered, waiting = {}, {}, {}
local running,started,generating = false,false,false
local function clearWaiting(part)
    local connections=waiting[part]
    if connections then
        waiting[part]=nil
        for _,connection in ipairs(connections) do connection:Disconnect() end
    end
end
local function remove(part)
    clearWaiting(part)
    local id=registered[part]
    if not id then return end
    registered[part]=nil
    local group=groups[id]
    if not group then return end
    group.parts[part]=nil
    if group.renderer then group.renderer:Remove(part) end
    if not next(group.parts) then
        groups[id]=nil
        if group.renderer then group.renderer:Destroy() end
    end
end
local function addView(group,part)
    local ok,err=pcall(group.renderer.Add,group.renderer,part,workspace:GetServerTimeNow())
    if not ok then
        group.renderer:Remove(part)
        warn("[game1][water] surface unavailable: "..tostring(err))
    end
end
local function generate(id,group)
    generating=true
    group.pending=true
    task.spawn(function()
        local ok,result=pcall(Renderer.new,group.profile)
        generating=false
        group.pending=false
        if groups[id]~=group then if ok then result:Destroy() end; return end
        if not ok then
            group.failed=true
            warn("[game1][water] texture unavailable; using authored flat surface: "..tostring(result))
            return
        end
        group.renderer=result
        for member in pairs(group.parts) do addView(group,member) end
    end)
end
local function wake()
    if running then return end
    running=true
    task.spawn(function()
        local nextCheck=0
        while next(groups) do
            local now=workspace:GetServerTimeNow()
            local camera=workspace.CurrentCamera
            local active=false
            local canCheck=now>=nextCheck
            if canCheck then nextCheck=now+0.25 end
            if camera then
                local point=camera.CFrame.Position
                for id,group in pairs(groups) do
                    if group.renderer then
                        local ok,err=pcall(group.renderer.Step,group.renderer,now,point)
                        if not ok then
                            group.renderer:Destroy();group.renderer=nil;group.failed=true
                            warn("[game1][water] renderer stopped: "..tostring(err))
                        else active=active or not group.renderer.sleeping end
                    elseif canCheck and not generating and not group.failed and not group.pending then
                        for part in pairs(group.parts) do
                            if Profile.Near(part,point,Profile.AnimationDistance(part,group.profile)+12) then generate(id,group);break end
                        end
                    end
                end
            end
            task.wait(active and 1/30 or 0.25)
        end
        running=false
    end)
end
local function add(part)
    if registered[part] or not part:IsA("Part") or not part:IsDescendantOf(workspace) then return end
    local id=part:GetAttribute(Profile.GroupAttribute)
    local data=part:GetAttribute(Profile.DataAttribute)
    -- Streaming can deliver the tag before its attributes. Register only
    -- once both arrive; disconnect the temporary listeners on removal.
    if id==nil or data==nil then
        if not waiting[part] then
            waiting[part]={part:GetAttributeChangedSignal(Profile.GroupAttribute):Connect(function() add(part) end),
                part:GetAttributeChangedSignal(Profile.DataAttribute):Connect(function() add(part) end)}
        end
        return
    end
    clearWaiting(part)
    local p,err=Profile.Decode(HttpService,data,part)
    if type(id)~="string" or id=="" or not p then
        warn("[game1][water] invalid authored group: "..tostring(err));return
    end
    local group=groups[id]
    if group and group.data~=data then
        warn("[game1][water] conflicting group profiles: "..id);return
    end
    local ok,reason=Profile.ValidatePart(part)
    if not ok then warn("[game1][water] "..reason);return end
    registered[part]=id
    if group then
        group.parts[part]=true
        if group.renderer then addView(group,part) end
    else
        groups[id]={data=data,profile=p,parts={[part]=true}}
    end
    wake()
end
function Controller.Start()
    if started then return end
    started=true
    CollectionService:GetInstanceAddedSignal(Profile.Tag):Connect(add)
    CollectionService:GetInstanceRemovedSignal(Profile.Tag):Connect(remove)
    for _,part in ipairs(CollectionService:GetTagged(Profile.Tag)) do add(part) end
end
return Controller
