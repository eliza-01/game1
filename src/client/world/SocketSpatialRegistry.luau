-- One event-maintained registry for world interaction prompts AND fireplace
-- information. Server-authored prompts remain authoritative, including their
-- Enabled/action state. No extra Parts, network traffic or periodic world scan.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Grid = require(World:WaitForChild("SpatialEnvelopeGrid"))
local House = require(World:WaitForChild("HouseSocketContract"))
local Campfire = require(World:WaitForChild("CampfireSocketContract"))
local Options = require(Shared:WaitForChild("GameOptionsRegistry"))
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Registry = {}
local grid = Grid.new(64)
local sockets, prompts, groups, dirty, fireWatches = {}, {}, {}, {}, {}
local started, configurePrompt, removePromptView = false, nil, nil
local socketCount, promptCount, groupCount = 0, 0, 0
local reach = math.max(House.MaxDebugRadius, Campfire.Fire.radius)
for _, definition in ipairs(House.Definitions) do
    if definition.interact then reach = math.max(reach, definition.radius) end
end
local wind = Options.socketRanges and Options.socketRanges.windmill
    and Options.socketRanges.windmill.windmill_door_handle_socket
reach = math.max(reach, wind and wind.useRadius or 8) + 0.05
local totals = {queries=0, emptyQueries=0, checkedEnvelopes=0, candidates=0,
    reindexes=0, bucketChanges=0, activations=0, deactivations=0}
local consumers = {interaction={active={},groups=0,sockets=0}, fireplace={active={},groups=0,sockets=0}}
local function disconnect(connections)
    for _, connection in ipairs(connections) do connection:Disconnect() end
    table.clear(connections)
end
local function frameOf(socket)
    if socket:IsA("Bone") then return socket.TransformedWorldCFrame end
    return socket.WorldCFrame
end
local function ownerOf(socket)
    local node, fallback = socket.Parent, nil
    while node and node ~= Workspace do
        if node:IsA("Model") then
            fallback = fallback or node
            if node:GetAttribute("Game1RealEstateSlug") ~= nil
                or node:GetAttribute("Game1DecoAssetSlug") ~= nil
                or node:GetAttribute("LandscapeAssetSlug") ~= nil then return node end
        end
        node = node.Parent
    end
    return fallback or socket.Parent or socket
end
local function setOwner(entry, owner)
    if entry.owner == owner then return end
    local old = entry.owner
    if old then
        groups[old] = groups[old] - 1
        if groups[old] == 0 then groups[old] = nil; groupCount = groupCount - 1 end
    end
    entry.owner = owner
    if owner then
        if not groups[owner] then groups[owner] = 0; groupCount = groupCount + 1 end
        groups[owner] = groups[owner] + 1
    end
end
local function erase(entry)
    dirty[entry] = nil
    grid:Remove(entry)
    disconnect(entry.frameConnections)
    entry.ancestry:Disconnect()
    local owner = entry.owner
    setOwner(entry, nil)
    sockets[entry.socket] = nil
    socketCount = socketCount - 1
    for _, state in pairs(consumers) do
        if state.active[entry] then
            state.active[entry] = nil
            state.sockets = state.sockets - 1
            local remaining = false
            for other in pairs(state.active) do
                if other.owner == owner then remaining = true; break end
            end
            if owner and not remaining then state.groups = math.max(0, state.groups - 1) end
            totals.deactivations = totals.deactivations + 1
        end
    end
end
local function maybeErase(entry)
    if not entry.fire and not next(entry.prompts) then erase(entry) end
end
local function mark(entry, rebind)
    if sockets[entry.socket] ~= entry then return end
    if rebind then entry.rebind = true end
    dirty[entry] = true
end
local function bindFrame(entry)
    disconnect(entry.frameConnections)
    entry.rebind = false
    entry.hinge, entry.carrier, entry.rigidDoor = nil, nil, nil
    setOwner(entry, ownerOf(entry.socket))
    local function changed() mark(entry, false) end
    local node = entry.socket
    while node and node ~= Workspace do
        if node:IsA("Attachment") then
            table.insert(entry.frameConnections, node:GetPropertyChangedSignal("CFrame"):Connect(changed))
            if node:IsA("Bone") then
                -- WindmillDoorVisual rotates this hinge in place. Index the
                -- whole sweep, not each rendered Transform. No per-frame
                -- index updates for the rotating hinge; exact frame is live.
                if node.Name == "windmill_door_socket" then entry.hinge = node
                else table.insert(entry.frameConnections, node:GetPropertyChangedSignal("Transform"):Connect(changed)) end
            end
        elseif node:IsA("BasePart") then
            entry.carrier = node
            table.insert(entry.frameConnections, node:GetPropertyChangedSignal("CFrame"):Connect(changed))
            -- Rigid authored doors rotate about a stable Model pivot. Use
            -- the sweep as broadphase, even if replication coalesces CFrame
            -- notifications during the server tween.
            local ancestor = node.Parent
            while ancestor and ancestor ~= Workspace do
                if ancestor:IsA("Model") and ancestor.Name == "DoorAssembly"
                    and ancestor:GetAttribute("Game1DoorPivotMode") == "rigid_model" then
                    entry.rigidDoor = ancestor
                    for _, name in ipairs({"Game1DoorMoving", "Game1DoorOpen", "Game1DoorClosedWorldPivot"}) do
                        table.insert(entry.frameConnections, ancestor:GetAttributeChangedSignal(name):Connect(changed))
                    end
                    break
                end
                ancestor = ancestor.Parent
            end
            break
        end
        node = node.Parent
    end
end
local function reindex(entry)
    if entry.rebind then bindFrame(entry) end
    if not entry.carrier or not entry.socket:IsDescendantOf(Workspace) then
        grid:Remove(entry); entry.frame = nil; return
    end
    entry.frame = frameOf(entry.socket)
    local center, padding = entry.frame.Position, reach
    if entry.hinge then
        -- Hinge Transform is rotation-only (WindmillDoorVisual). The sum of
        -- descendant rest offsets and non-hinge translations bounds every
        -- possible handle position, including intermediate door angles.
        center = entry.hinge.TransformedWorldCFrame.Position
        local node = entry.socket
        while node and node ~= entry.hinge do
            if node:IsA("Attachment") then
                padding = padding + node.CFrame.Position.Magnitude
                if node:IsA("Bone") then padding = padding + node.Transform.Position.Magnitude end
            end
            node = node.Parent
        end
    elseif entry.rigidDoor then
        center = entry.rigidDoor:GetPivot().Position
        padding = padding + (entry.frame.Position - center).Magnitude
    end
    entry.center, entry.padding = center, padding
    totals.reindexes = totals.reindexes + 1
    if grid:Set(entry, center.X, center.Z, padding) then totals.bucketChanges = totals.bucketChanges + 1 end
end
local function ensure(socket)
    local entry = sockets[socket]
    if entry then return entry end
    entry = {socket=socket, prompts={}, fire=false, frameConnections={}, rebind=true}
    sockets[socket] = entry
    socketCount = socketCount + 1
    entry.ancestry = socket.AncestryChanged:Connect(function() mark(entry, true) end)
    reindex(entry)
    return entry
end
local function detachPrompt(prompt, record)
    local entry = record.entry
    if not entry then return end
    record.entry = nil
    entry.prompts[prompt] = nil
    promptCount = promptCount - 1
    removePromptView(prompt, entry.socket)
    maybeErase(entry)
end
local function refreshPrompt(prompt, record)
    if prompts[prompt] ~= record then return end
    local parent = prompt.Parent
    local definition = parent and parent:IsA("Attachment") and prompt:IsDescendantOf(Workspace)
        and configurePrompt(prompt) or nil
    if record.entry and (not definition or record.entry.socket ~= parent) then detachPrompt(prompt, record) end
    if not definition then return end
    local entry = ensure(parent)
    if not record.entry then record.entry = entry; promptCount = promptCount + 1 end
    entry.prompts[prompt] = definition
end
local function watchFire(socket)
    if fireWatches[socket] then return end
    local function refresh()
        if not fireWatches[socket] then return end
        if type(socket:GetAttribute("Game1FireplaceFuelState")) == "string"
            and socket:IsDescendantOf(Workspace) then
            ensure(socket).fire = true
        else
            local entry = sockets[socket]
            if entry then entry.fire = false; maybeErase(entry) end
        end
    end
    fireWatches[socket] = socket:GetAttributeChangedSignal("Game1FireplaceFuelState"):Connect(refresh)
    refresh()
end
local function listen(instance)
    if instance:IsA("Attachment") and (instance.Name == "fireplace_01_socket" or instance.Name == "fire_socket") then
        watchFire(instance)
    elseif instance:IsA("ProximityPrompt") and (instance.Name == "Game1HouseInteraction"
        or instance.Name == "Game1HouseInteractionAlternate") and not prompts[instance] then
        local record = {connections={}}
        prompts[instance] = record
        local function refresh() refreshPrompt(instance, record) end
        table.insert(record.connections, instance.AncestryChanged:Connect(refresh))
        for _, attribute in ipairs({"Game1SocketDomain", "Game1SocketName", "Game1HouseSocketName"}) do
            table.insert(record.connections, instance:GetAttributeChangedSignal(attribute):Connect(refresh))
        end
        table.insert(record.connections, instance:GetPropertyChangedSignal("KeyboardKeyCode"):Connect(refresh))
        refresh()
    end
end
local function remove(instance)
    local fireWatch = fireWatches[instance]
    if fireWatch then fireWatches[instance] = nil; fireWatch:Disconnect() end
    local record = prompts[instance]
    if record then
        prompts[instance] = nil
        disconnect(record.connections)
        detachPrompt(instance, record)
    end
    local entry = sockets[instance]
    if entry then
        entry.fire = false
        -- DescendantRemoving may precede the prompt's own removal signal.
        for prompt in pairs(entry.prompts) do
            local child = prompts[prompt]
            if child then remove(prompt) end
        end
        if sockets[instance] == entry then maybeErase(entry) end
    end
end
function Registry.Start(configure, removed)
    if started then return end
    started, configurePrompt, removePromptView = true, configure, removed
    Workspace.DescendantAdded:Connect(listen)
    Workspace.DescendantRemoving:Connect(remove)
    for _, instance in ipairs(Workspace:GetDescendants()) do listen(instance) end
end

-- Only used for explicit per-player debug radius changes, not a frame scan.
function Registry.ForEachPrompt(callback)
    for prompt, record in pairs(prompts) do
        if record.entry then callback(prompt) end
    end
end
function Registry.Frame(entry)
    if entry.hinge or entry.rigidDoor then return frameOf(entry.socket) end
    return entry.frame
end

local function query(position, kind)
    -- Coalesced dirty records only: no iteration over all registered sockets.
    for entry in pairs(dirty) do
        dirty[entry] = nil
        if sockets[entry.socket] == entry then reindex(entry) end
    end
    local state = assert(consumers[kind], "unknown socket consumer")
    local result, active, activeGroups = {}, {}, {}
    local nGroups = 0
    totals.queries = totals.queries + 1
    local bucket = position and grid:Query(position.X, position.Z)
    if bucket then
        for entry in pairs(bucket) do
            local eligible = (kind == "fireplace" and entry.fire)
                or (kind == "interaction" and next(entry.prompts) ~= nil)
            if eligible then
                totals.checkedEnvelopes = totals.checkedEnvelopes + 1
                local relative = entry.center - position
                if relative:Dot(relative) <= entry.padding * entry.padding
                    and entry.socket:IsDescendantOf(Workspace) then
                    result[#result+1] = entry
                    active[entry] = true
                    if not state.active[entry] then totals.activations = totals.activations + 1 end
                    if entry.owner and not activeGroups[entry.owner] then
                        activeGroups[entry.owner] = true; nGroups = nGroups + 1
                    end
                end
            end
        end
    end
    for entry in pairs(state.active) do
        if not active[entry] then totals.deactivations = totals.deactivations + 1 end
    end
    state.active, state.sockets, state.groups = active, #result, nGroups
    totals.candidates = totals.candidates + #result
    if #result == 0 then totals.emptyQueries = totals.emptyQueries + 1 end
    return result
end
Registry.Query = PerformanceProbe.Wrap("World.SocketSpatialQuery", query)
function Registry.Stats()
    local result = table.clone(totals)
    result.registeredSockets, result.registeredPrompts, result.registeredGroups = socketCount, promptCount, groupCount
    result.interactionCandidates, result.interactionGroups = consumers.interaction.sockets, consumers.interaction.groups
    result.fireplaceCandidates, result.fireplaceGroups = consumers.fireplace.sockets, consumers.fireplace.groups
    return result
end
return table.freeze(Registry)
