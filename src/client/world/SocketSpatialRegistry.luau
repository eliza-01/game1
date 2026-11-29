-- Shared client activation coordinator for interaction and fireplace HUD.
-- Spatial grid contains registered Activation Volumes, never individual sockets.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Grid = require(World:WaitForChild("SpatialEnvelopeGrid"))
local Geometry = require(World:WaitForChild("SocketVolumeGeometry"))
local Bindings = require(World:WaitForChild("SocketVolumeBindings"))
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local PlotActivationGroups = require(script.Parent:WaitForChild("PlotActivationGroups"))
local Registry = {}
local grid = Grid.new(64)
local owners, dirtyOwners, dirtyGroups = {}, {}, {}
local identityWatches = {}
local identityAttributes = {Game1RealEstateSlug=true,Game1DecoAssetSlug=true,LandscapeAssetSlug=true}
local socketEntries, movingGroups = {}, {}
local cachedBucket, cellX, cellZ, bucketRevision = nil,nil,nil,-1
local started, configurePrompt, removePromptView = false, nil, nil
local revision, cachedRevision, cachedPosition = 0, -1, nil
local active = {}
local totals = {queries=0,emptyQueries=0,checkedEnvelopes=0,candidates=0,reindexes=0,bucketChanges=0,activations=0,deactivations=0,membershipCacheHits=0}
local counts = {interaction=0,fireplace=0}
local function disconnect(list)
    for _, c in ipairs(list) do c:Disconnect() end
    table.clear(list)
end
local function mark(owner)
    if owners[owner] then dirtyOwners[owner]=true end
end
local function dropGroup(group)
    grid:Remove(group)
    dirtyGroups[group]=nil
    movingGroups[group]=nil
    revision+=1
end
local plotGroups=PlotActivationGroups.new(Workspace,function(group) dirtyGroups[group]=true end,dropGroup,mark)
local function clearGroups(state, keepPlot)
    for _, group in pairs(state.groups) do
        dropGroup(group)
        disconnect(group.connections)
    end
    for socket, entry in pairs(state.entries) do
        socketEntries[socket]=nil
        entry.group.entries[entry]=nil
        for prompt in pairs(entry.prompts) do removePromptView(prompt,socket) end
    end
    if state.plotGroup and not keepPlot then
        plotGroups:Release(state.plotGroup,state.owner)
        state.plotGroup=nil
    end
    disconnect(state.promptConnections)
    disconnect(state.pathConnections)
    table.clear(state.groups)
    table.clear(state.entries)
    revision += 1
end
local function removeOwner(owner)
    local state=owners[owner]
    if not state then return end
    clearGroups(state)
    disconnect(state.connections)
    owners[owner]=nil
    dirtyOwners[owner]=nil
end
local function reindex(group)
    local frame,size
    if group.isPlot then frame,size=plotGroups:Frame(group)
    else frame,size=Bindings.World(group.owner,group.anchor,group.definition.volume,false) end
    if frame == group.frame and size == group.size then return end
    group.frame,group.size=frame,size
    if not frame then grid:Remove(group) else
        if grid:SetBounds(group,Geometry.BoundsXZ(frame,size)) then totals.bucketChanges+=1 end
    end
    totals.reindexes+=1
    revision+=1
end
local function watchGroup(group)
    local function changed() dirtyGroups[group]=true end
    local node=group.anchor
    if node==group.owner then
        table.insert(group.connections,node:GetPropertyChangedSignal("WorldPivot"):Connect(changed))
        table.insert(group.connections,node:GetPropertyChangedSignal("PrimaryPart"):Connect(function() mark(group.owner) end))
        node=node.PrimaryPart
    end
    while node and node~=group.owner do
        if node:IsA("Attachment") then
            table.insert(group.connections,node:GetPropertyChangedSignal("CFrame"):Connect(changed))
            if node:IsA("Bone") then table.insert(group.connections,node:GetPropertyChangedSignal("Transform"):Connect(changed)) end
        elseif node:IsA("BasePart") then
            table.insert(group.connections,node:GetPropertyChangedSignal("CFrame"):Connect(changed))
            table.insert(group.connections,node:GetPropertyChangedSignal("Size"):Connect(changed))
            local carrier=node
            local function motionChanged()
                movingGroups[group]=if not carrier.Anchored then true else nil
                changed()
            end
            table.insert(group.connections,carrier:GetPropertyChangedSignal("Anchored"):Connect(motionChanged))
            motionChanged()
            break
        end
        node=node.Parent
    end
end
local function rebuild(owner)
    local state=owners[owner]
    if not state then return end
    local data=Bindings.Definition(owner)
    local wantsPlot=false
    if data then
        for _,socket in pairs(data.sockets) do
            if socket.group==Bindings.PlotGroup then wantsPlot=true;break end
        end
    end
    local folder=if wantsPlot then Bindings.PlotFolder(owner) else nil
    clearGroups(state,folder~=nil and state.plotGroup~=nil and state.plotGroup.folder==folder)
    state.missingPlot=wantsPlot and folder==nil
    if state.missingPlot and not state.warnedPlot then
        warn("[game1][sockets] Plot activation requires explicit plot ownership",owner:GetFullName())
    end
    state.warnedPlot=state.missingPlot
    if not data or not owner:IsDescendantOf(Workspace) then return end
    if folder and not state.plotGroup then state.plotGroup=plotGroups:Acquire(folder,owner) end
    -- Watch explicit hierarchy identity even when it is currently invalid.
    if wantsPlot then
        local node=owner.Parent
        while node and node~=Workspace do
            table.insert(state.pathConnections,node:GetPropertyChangedSignal("Name"):Connect(function() mark(owner) end))
            node=node.Parent
        end
    end
    local anchors=Bindings.Anchors(owner)
    for id, definition in pairs(data.groups) do
        local anchor=anchors[definition.anchor]
        if not anchor then continue end
        local group={owner=owner,id=id,definition=definition,anchor=anchor,entries={},connections={}}
        state.groups[id]=group
        watchGroup(group)
        reindex(group)
    end
    for key in pairs(data.sockets) do
        local binding=Bindings.Resolve(owner,key,anchors)
        local socket=anchors[key]
        if not socket or not socket:IsA("Attachment") then continue end
        local group=binding and (if binding.isPlot then state.plotGroup else state.groups[binding.definition.group])
        if not group or not socket then continue end
        local entry={socket=socket,binding=binding,prompts={},group=group}
        for _, prompt in ipairs(socket:GetChildren()) do
            if prompt:IsA("ProximityPrompt") then
                for _, attr in ipairs({"Game1SocketDomain","Game1SocketName","Game1HouseSocketName"}) do
                    table.insert(state.promptConnections,prompt:GetAttributeChangedSignal(attr):Connect(function() mark(owner) end))
                end
                local def=configurePrompt(prompt)
                if def then entry.prompts[prompt]=def end
            end
        end
        group.entries[entry]=true
        state.entries[socket]=entry
        socketEntries[socket]=entry
    end
end
local function considerOwner(owner)
    if not owner or not owner:IsDescendantOf(Workspace) then return end
    if not Bindings.Definition(owner) then
        removeOwner(owner)
        return
    end
    if owners[owner] then return end
    local state={owner=owner,groups={},entries={},connections={},promptConnections={},pathConnections={}}
    owners[owner]=state
    local function changed(item)
        if item:IsA("Attachment") or item:IsA("ProximityPrompt") or item:IsA("BasePart") then mark(owner) end
    end
    table.insert(state.connections,owner.DescendantAdded:Connect(changed))
    table.insert(state.connections,owner.DescendantRemoving:Connect(changed))
    table.insert(state.connections,owner.AncestryChanged:Connect(function()
        if not owner:IsDescendantOf(Workspace) then removeOwner(owner) else mark(owner) end
    end))
    mark(owner)
end
-- Model identity can replicate AFTER the model and its socket descendants.
-- Subscribe before reading identity; one event per model, no periodic scan.
local function consider(instance)
    if instance:IsA("Model") then
        if not identityWatches[instance] then
            identityWatches[instance]=instance.AttributeChanged:Connect(function(name)
                if not identityAttributes[name] then return end
                considerOwner(instance)
                mark(instance)
            end)
        end
        considerOwner(instance)
    elseif instance:IsA("Attachment") or instance:IsA("ProximityPrompt") then
        considerOwner(Bindings.Owner(instance))
    end
end
function Registry.Start(configure, removed)
    if started then return end
    started,configurePrompt,removePromptView=true,configure,removed
    Workspace.DescendantAdded:Connect(consider)
    Workspace.DescendantRemoving:Connect(function(instance)
        local connection=identityWatches[instance]
        if connection then
            connection:Disconnect()
            identityWatches[instance]=nil
            removeOwner(instance)
        end
    end)
    for _, instance in ipairs(Workspace:GetDescendants()) do consider(instance) end
    print(string.format("[game1][sockets] M666 client · manifest r%d",Bindings.Revision()))
end
local function flush()
    for owner in pairs(dirtyOwners) do dirtyOwners[owner]=nil; rebuild(owner) end
    for group in pairs(dirtyGroups) do dirtyGroups[group]=nil; reindex(group) end
    for group in pairs(movingGroups) do reindex(group) end
end
local function membership(position)
    flush()
    if cachedRevision==revision and cachedPosition==position then totals.membershipCacheHits+=1; return active end
    local nextActive={}
    local bucket=nil
    if position then
        local x,z=math.floor(position.X/grid.size),math.floor(position.Z/grid.size)
        if x~=cellX or z~=cellZ or bucketRevision~=revision then
            cachedBucket=grid:Query(position.X,position.Z)
            cellX,cellZ,bucketRevision=x,z,revision
        end
        bucket=cachedBucket
    end
    if bucket then
        for group in pairs(bucket) do
            totals.checkedEnvelopes+=1
            if group.frame and Geometry.Contains(group.frame,group.size,position) then
                nextActive[group]=true
                if not active[group] then totals.activations+=1 end
            end
        end
    end
    for group in pairs(active) do if not nextActive[group] then totals.deactivations+=1 end end
    cachedPosition,cachedRevision,active=position,revision,nextActive
    return active
end
local function query(position,kind)
    local result={}
    totals.queries+=1
    for group in pairs(membership(position)) do
        for entry in pairs(group.entries) do
            local eligible=if kind=="fireplace" then typeof(entry.socket:GetAttribute("Game1FireplaceFuelState"))=="string" else next(entry.prompts)~=nil
            if eligible then result[#result+1]=entry end
        end
    end
    counts[kind]=#result
    totals.candidates+=#result
    if #result==0 then totals.emptyQueries+=1 end
    return result
end
Registry.Query=PerformanceProbe.Wrap("World.SocketSpatialQuery", query)
function Registry.Use(entry,position) return Bindings.Use(entry.binding,position) end
function Registry.Aim(entry,origin,direction) return Bindings.Aim(entry.binding,origin,direction) end
function Registry.Get(socket) return socketEntries[socket] end
-- On-demand debug only; include nearby sleeping groups, no global scan.
function Registry.DebugVolumes(position)
    local current=membership(position)
    local result={}
    local bucket=position and grid:Query(position.X,position.Z)
    if not bucket then return result end
    for group in pairs(bucket) do
        if group.frame then
            result[#result+1]={anchor=group.anchor,frame=group.frame,size=group.size,kind="activation",id=if group.isPlot then "Plot "..group.folder.Name else group.id,active=current[group]==true}
        end
        for entry in pairs(group.entries) do
            local binding=entry.binding
            for _, kind in ipairs({"use","aim"}) do
                local frame,size=Bindings.World(binding.owner,binding.anchor,binding.definition[kind],binding.stable)
                if frame then result[#result+1]={anchor=binding.anchor,frame=frame,size=size,kind=kind,id=binding.key,active=current[group]==true} end
            end
        end
    end
    return result
end
function Registry.Stats()
    local result=table.clone(totals)
    result.registeredGroups=grid.count
    result.interactionCandidates=counts.interaction
    result.fireplaceCandidates=counts.fireplace
    result.registeredSockets=0
    result.registeredPrompts=0
    result.interactionGroups=0
    result.fireplaceGroups=0
    local function countGroup(group)
        local interaction,fireplace=false,false
        for entry in pairs(group.entries) do
            result.registeredSockets+=1
            for _ in pairs(entry.prompts) do result.registeredPrompts+=1;interaction=true end
            if typeof(entry.socket:GetAttribute("Game1FireplaceFuelState"))=="string" then fireplace=true end
        end
        if interaction then result.interactionGroups+=1 end
        if fireplace then result.fireplaceGroups+=1 end
    end
    result.plotGroups=0
    result.missingPlotVolumes=0
    result.missingPlotOwners=0
    for _,state in pairs(owners) do
        if state.missingPlot then result.missingPlotOwners+=1 end
        for _,group in pairs(state.groups) do countGroup(group) end
    end
    for _,group in pairs(plotGroups.byFolder) do
        result.plotGroups+=1
        if not group.frame then result.missingPlotVolumes+=1 end
        countGroup(group)
    end
    result.activeGroups=0
    for _ in pairs(active) do result.activeGroups+=1 end
    return result
end
return table.freeze(Registry)
