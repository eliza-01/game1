-- Shared broad phase for streamed map presentation. Static entries are
-- indexed once and invalidated by pose/topology events; physical/animated
-- anchors refresh only at the caller's existing observation cadence.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Grid = require(Shared:WaitForChild("world"):WaitForChild("SpatialEnvelopeGrid"))
local Index = {}
Index.__index = Index

local function disconnect(list)
    for _, connection in ipairs(list) do connection:Disconnect() end
    table.clear(list)
end

function Index.new(positionOf)
    return setmetatable({grid=Grid.new(64), entries={}, dirty={}, moving={}, positionOf=positionOf}, Index)
end

function Index:Remove(key)
    local state = self.entries[key]
    if not state then return end
    self.entries[key], self.dirty[key], self.moving[key] = nil, nil, nil
    self.grid:Remove(key)
    state.ancestry:Disconnect()
    disconnect(state.connections)
end

function Index:_bind(key, state)
    disconnect(state.connections)
    self.moving[key] = nil
    self.dirty[key] = true
    if not key:IsDescendantOf(Workspace) then return end
    local function changed() if self.entries[key] == state then self.dirty[key] = true end end
    local function rebind()
        if self.entries[key] == state then self:_bind(key,state) end
    end
    local function watch(signal, callback)
        table.insert(state.connections, signal:Connect(callback))
    end
    local carrier = key
    if key:IsA("Model") then
        watch(key:GetPropertyChangedSignal("WorldPivot"), changed)
        watch(key:GetPropertyChangedSignal("PrimaryPart"), rebind)
        carrier = key.PrimaryPart or key:FindFirstChildWhichIsA("BasePart", true)
        local function topology(child)
            if child:IsA("BasePart") then
                -- Removing fires before the child leaves. Rebind after that.
                if state.rebindPending then return end
                state.rebindPending = true
                task.defer(function()
                    state.rebindPending = false
                    rebind()
                end)
            end
        end
        watch(key.DescendantAdded, topology)
        watch(key.DescendantRemoving, topology)
    else
        while carrier and carrier:IsA("Attachment") do
            watch(carrier:GetPropertyChangedSignal("CFrame"), changed)
            if carrier:IsA("Bone") then watch(carrier:GetPropertyChangedSignal("Transform"), changed) end
            carrier = carrier.Parent
        end
        watch(key:GetPropertyChangedSignal("WorldPosition"), changed)
    end
    if carrier and carrier:IsA("BasePart") then
        watch(carrier:GetPropertyChangedSignal("CFrame"), changed)
        watch(carrier:GetPropertyChangedSignal("Anchored"), rebind)
        if not carrier.Anchored then self.moving[key] = true end
        if not key:IsA("Model") then
            -- Animator/physics can change effective pose without signals.
            local ancestor = carrier.Parent
            while ancestor and ancestor ~= Workspace do
                if ancestor:IsA("Model") then
                    if ancestor:FindFirstChildOfClass("AnimationController") or ancestor:FindFirstChildOfClass("Humanoid") then
                        self.moving[key] = true
                    end
                    local function topology(child)
                        if child:IsA("AnimationController") or child:IsA("Humanoid") then rebind() end
                    end
                    watch(ancestor.ChildAdded, topology)
                    watch(ancestor.ChildRemoved, topology)
                end
                ancestor = ancestor.Parent
            end
        end
    elseif not key:IsA("Model") then
        self.moving[key] = true -- unknown carrier, conservative refresh
    end
end

function Index:Track(key)
    if self.entries[key] then return end
    local state = {connections={}}
    self.entries[key] = state
    state.ancestry = key.AncestryChanged:Connect(function()
        if self.entries[key] == state then self:_bind(key,state) end
    end)
    self:_bind(key,state)
end

function Index:Invalidate(key)
    if self.entries[key] then self.dirty[key] = true end
end

function Index:_refresh(key)
    local pos = self.entries[key] and key:IsDescendantOf(Workspace) and self.positionOf(key)
    if pos then self.grid:Set(key,pos.X,pos.Z,0) else self.grid:Remove(key) end
end

function Index:Query(origin, radius)
    for key in pairs(self.moving) do self.dirty[key] = true end
    local pending = self.dirty
    self.dirty = {}
    for key in pairs(pending) do self:_refresh(key) end
    return self.grid:QueryRadius(origin.X,origin.Z,radius)
end

return Index
