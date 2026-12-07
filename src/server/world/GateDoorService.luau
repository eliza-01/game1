-- Server authority for rigid Gates 01 only. One tween per active transition;
-- one shared 5 Hz proximity pass, no per-gate loops or interaction objects.
local Players=game:GetService("Players")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local TweenService=game:GetService("TweenService")
local Workspace=game:GetService("Workspace")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local World=Shared:WaitForChild("world")
local Options=require(Shared:WaitForChild("GameOptionsRegistry"))
local Grid=require(World:WaitForChild("SpatialEnvelopeGrid"))
local Proximity=require(script.Parent:WaitForChild("GateProximity"))
local SpatialRoot=require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Assembly=require(script.Parent:WaitForChild("GatePivotAssembly"))
local Environment=require(script.Parent:WaitForChild("EnvironmentAssetService"))
local Service={}
local entries,pending,active={},{},{}
local grid=Grid.new(32)
local running=false
local started=false
local settings=Options.assetMechanics and Options.assetMechanics.gates_01

local function occupied(entry)
    -- Bounded query, only actors. Include both leaves' conservative swept
    -- envelopes so nobody is trapped when closing collisions are restored.
    local actors={}
    for _,player in ipairs(Players:GetPlayers()) do
        if player.Character then table.insert(actors,player.Character) end
    end
    for _,name in ipairs({"NPCs","Monsters"}) do
        local folder=Workspace:FindFirstChild(name)
        if folder then table.insert(actors,folder) end
    end
    if #actors==0 then return false end
    local params=OverlapParams.new()
    params.FilterType=Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances=actors
    params.MaxParts=1
    params.RespectCanCollide=true
    return #Workspace:GetPartBoundsInBox(entry.binding.sweepFrame,entry.binding.sweepSize,params)>0
end

-- Recheck at completion: a player may have entered between scheduler ticks.
local function hasNearbyPlayer(entry)
    local squared=settings.closeDistance*settings.closeDistance
    for _,player in ipairs(Players:GetPlayers()) do
        local root=SpatialRoot.Get(player)
        if root and Proximity.DistanceSquared(entry.binding,root.Position)<=squared then return true end
    end
    return false
end

local function collision(entry,closed)
    for _,pair in ipairs(entry.binding.pairs) do
        if pair.leaf.Parent then
            if closed then pair.leaf.CanQuery=true end
            pair.leaf.CanCollide=closed
            if not closed then pair.leaf.CanQuery=false end
        end
    end
end

local function stopTween(entry)
    local motion=entry.motion
    entry.motion=nil
    if not motion then return end
    motion.changed:Disconnect()
    motion.completed:Disconnect()
    motion.tween:Cancel()
    motion.tween:Destroy()
    motion.value:Destroy()
end

local function publishState(model,entry,open)
    entry.open=open
    model:SetAttribute("Game1GateOpen",open)
    model:SetAttribute("Game1GateMoving",false)
    active[model]=open and entry or nil
end

local transition
transition=function(model,entry,opening)
    if entries[model]~=entry or entry.motion then return end
    if not opening and occupied(entry) then return end
    active[model]=entry
    model:SetAttribute("Game1GateMoving",true)
    collision(entry,false)
    local value=Instance.new("NumberValue")
    value.Value=entry.fraction
    local duration=(opening and settings.openSeconds or settings.closeSeconds)*math.abs((opening and 1 or 0)-entry.fraction)
    local tween=TweenService:Create(value,TweenInfo.new(math.max(duration,0.01),Enum.EasingStyle.Quad,Enum.EasingDirection.InOut),{Value=opening and 1 or 0})
    local motion={value=value,tween=tween,opening=opening}
    entry.motion=motion
    motion.changed=value.Changed:Connect(function(fraction)
        if entries[model]==entry and entry.motion==motion then
            entry.fraction=fraction
            Assembly.Apply(entry.binding,fraction,settings.reverse)
        end
    end)
    motion.completed=tween.Completed:Connect(function(playbackState)
        if entries[model]~=entry or entry.motion~=motion then return end
        stopTween(entry)
        if playbackState~=Enum.PlaybackState.Completed then
            -- Unexpected cancellation: fail safe open.
            entry.fraction=1
            Assembly.Apply(entry.binding,1,settings.reverse)
            publishState(model,entry,true)
            return
        end
        entry.fraction=opening and 1 or 0
        Assembly.Apply(entry.binding,entry.fraction,settings.reverse)
        if not opening and (hasNearbyPlayer(entry) or occupied(entry)) then
            -- Someone entered during the non-colliding transition. Reopen
            -- instead of enabling a solid leaf on top of them.
            transition(model,entry,true)
            return
        end
        collision(entry,not opening)
        publishState(model,entry,opening)
    end)
    tween:Play()
end

local function clear(model)
    pending[model]=nil
    local entry=entries[model]
    if not entry then return end
    entries[model],active[model]=nil,nil
    grid:Remove(model)
    stopTween(entry)
    entry.removing:Disconnect()
    -- Restore only the pieces owned by this mechanic. The source asset and
    -- its saved collision settings have never been modified.
    Assembly.Apply(entry.binding,0,settings.reverse)
    for part,original in pairs(entry.original) do
        if part.Parent then
            part.CanCollide=false
            part.CanQuery=original.query
            part.CanCollide=original.collide
            part.Anchored=original.anchored
        end
    end
    model:SetAttribute("Game1GateOpen",nil)
    model:SetAttribute("Game1GateMoving",nil)
    model.ModelStreamingMode=entry.streamingMode
end

-- Closed, distant gates are not visited. Query the shared spatial envelope
-- once per live player; only open/moving gates need an additional pass.
local function tick()
    local near,held={},{}
    local openSquared=settings.openDistance*settings.openDistance
    local closeSquared=settings.closeDistance*settings.closeDistance
    for _,player in ipairs(Players:GetPlayers()) do
        local root=SpatialRoot.Get(player)
        if root then
            local position=root.Position
            for model in pairs(grid:Query(position.X,position.Z) or {}) do
                local entry=entries[model]
                local distance=Proximity.DistanceSquared(entry.binding,position)
                if distance<=closeSquared then held[model]=true end
                if distance<=openSquared then near[model]=true end
            end
        end
    end
    for model in pairs(near) do
        local entry=entries[model]
        if not entry.open and not entry.motion then transition(model,entry,true) end
    end
    -- Only moving or open gates are visited here. Re-entry reverses closure.
    for model,entry in pairs(active) do
        if entry.motion then
            if not entry.motion.opening and (held[model] or occupied(entry)) then
                stopTween(entry)
                transition(model,entry,true)
            end
        elseif entry.open and not held[model] then
            transition(model,entry,false)
        end
    end
end

local function ensureScheduler()
    if running then return end
    running=true
    task.spawn(function()
        while next(entries) do
            tick()
            task.wait(0.2)
        end
        running=false
    end)
end

local function bind(model)
    if entries[model] or not model:IsDescendantOf(Workspace) then return end
    local binding,reason=Assembly.Bind(model,settings.reverse)
    if not binding then warn("[game1][gates] "..model:GetFullName()..": "..reason);return end
    local entry={binding=binding,open=false,fraction=0,
        original={},streamingMode=model.ModelStreamingMode}
    entries[model]=entry
    local center=binding.openingFrame.Position
    grid:Set(model,center.X,center.Z,Proximity.EnvelopeRadius(binding,settings.closeDistance))
    for _,pair in ipairs(binding.pairs) do
        for _,part in ipairs({pair.leaf,pair.handle}) do
            entry.original[part]={query=part.CanQuery,collide=part.CanCollide,anchored=part.Anchored}
            part.Anchored=true
        end
        pair.handle.CanCollide=false
        pair.handle.CanQuery=false
    end
    model.ModelStreamingMode=Enum.ModelStreamingMode.Atomic
    collision(entry,true)
    publishState(model,entry,false)
    entry.removing=model.DescendantRemoving:Connect(function(item)
        for _,part in pairs(binding.parts) do
            if item==part then task.defer(function() if entries[model]==entry then clear(model) end end);break end
        end
    end)
    ensureScheduler()
end

function Service.Start()
    if started then return end
    started=true
    if not settings then warn("[game1][gates] settings missing; Sync Rojo");return end
    Environment.Observe(function(model,definition)
        if not definition or definition.slug~="gates_01" then clear(model);return end
        if entries[model] or pending[model]==definition then return end
        pending[model]=definition
        task.defer(function()
            if pending[model]~=definition then return end
            pending[model]=nil
            if Environment.GetDefinition(model)==definition then bind(model) end
        end)
    end)
end

return table.freeze(Service)
