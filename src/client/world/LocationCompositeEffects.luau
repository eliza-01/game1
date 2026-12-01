-- Client visibility of authored effects in compiled Location composite roots.
-- One path-prefix subscription per resident parent; no Workspace descendant
-- listener, distance policy, timer or effect reconstruction.
local Paths = require(script.Parent:WaitForChild("LodPathBindings"))
local Effects = {}
Effects.__index = Effects

local function count(self, key)
    if self.diagnostics and self.diagnostics.enabled then self.diagnostics:Add(key) end
end

local function visualEffect(obj)
    return obj:IsA("Light") or obj:IsA("Fire") or obj:IsA("Smoke")
        or obj:IsA("Sparkles") or obj:IsA("ParticleEmitter")
        or obj:IsA("Beam") or obj:IsA("Trail")
end

local function write(self, obj, enabled)
    if obj.Enabled == enabled then return end
    obj.Enabled = enabled
    count(self, "compositeEffectWrites")
end

local function restore(self, obj, entry)
    if entry.connection then
        entry.connection:Disconnect()
        entry.connection = nil
    end
    if entry.saved ~= nil then
        -- A deferred external true notification may not have run yet.
        local desired = obj:GetAttribute("Game1GameplayFireEnabled")
        local saved = entry.saved or obj.Enabled
        if type(desired) == "boolean" then saved = desired end
        entry.saved = nil
        write(self, obj, saved)
    end
end

local function hide(self, state, obj, entry)
    if entry.saved ~= nil then return end
    -- Capture the current state, not a permanent default from initial bind.
    entry.saved = obj.Enabled
    entry.connection = obj:GetPropertyChangedSignal("Enabled"):Connect(function()
        -- Handles both immediate and deferred property signals. Our own false
        -- writes are no-ops here; observable external true writes stay hidden.
        if state.entries[obj] ~= entry or entry.saved == nil or not obj.Enabled then return end
        entry.saved = true
        count(self, "compositeEffectEvents")
        write(self, obj, false)
    end)
    write(self, obj, false)
end

local function addEffect(self, state, obj)
    if not visualEffect(obj) or state.entries[obj] or not obj:IsDescendantOf(state.root) then return end
    -- Runtime FULL bundles are client-owned geometry, not authored effects.
    local gameplay = type(obj:GetAttribute("Game1GameplayFireEnabled")) == "boolean"
    local parent = obj.Parent
    while parent and parent ~= state.root do
        if parent.Name == "__Game1RuntimeVisuals" then return end
        if (obj:IsA("ParticleEmitter") or obj:IsA("Light"))
            and (parent.Name == "fire_socket" or parent.Name == "fireplace_01_socket") then gameplay = true end
        parent = parent.Parent
    end
    local entry = {}
    state.entries[obj] = entry
    count(self, "compositeEffectEvents")
    if self.distanceEffects and self.distanceEffects:Owns(obj) then
        entry.distanceOwned = true
        self.distanceEffects:SetGeometry(obj,state,state.active)
        return
    end
    if gameplay then
        local function reconcile()
            if state.entries[obj] ~= entry then return end
            local desired = obj:GetAttribute("Game1GameplayFireEnabled")
            if type(desired) == "boolean" then write(self,obj,state.active and desired) end
        end
        entry.gameplayConnection = obj:GetAttributeChangedSignal("Game1GameplayFireEnabled"):Connect(reconcile)
        reconcile()
    end
    if not state.active then hide(self, state, obj, entry) end
end

local function release(self,obj,entry,state)
    if entry.distanceOwned then self.distanceEffects:ReleaseGeometry(obj,state); return end
    if entry.gameplayConnection then entry.gameplayConnection:Disconnect() end
    restore(self,obj,entry)
end

local function removeEffect(self, state, obj)
    local entry = state.entries[obj]
    if not entry then return end
    state.entries[obj] = nil
    release(self,obj,entry,state)
    count(self, "compositeEffectEvents")
end

local function unbindRoot(self, state)
    if not state.root then return end
    state.added:Disconnect()
    state.removing:Disconnect()
    state.root = nil
    for obj, entry in pairs(state.entries) do
        state.entries[obj] = nil
        release(self,obj,entry,state)
    end
end

local function activeFor(record, root)
    if record.actual == "UNLOADED" or not record.part then return false end
    -- A FULL bundle follows its technical root; a replacement root must not
    -- light up until its own FULL geometry is committed. Reduced geometry is
    -- independent of the technical root and may already be visible.
    return record.actual ~= "FULL" or record.part:IsDescendantOf(root)
end

local function bindRoot(self, state, root)
    if state.root == root then return end
    unbindRoot(self, state)
    count(self, "compositeRootChanges")
    if not root then return end
    state.root = root
    state.active = activeFor(state.record, root)
    state.added = root.DescendantAdded:Connect(function(obj)
        if state.root == root then addEffect(self, state, obj) end
    end)
    state.removing = root.DescendantRemoving:Connect(function(obj)
        if state.root == root then removeEffect(self, state, obj) end
    end)
    -- One initial discovery per streamed-in root. Afterwards only changed
    -- descendants and the cached effect set on actual LOD transitions.
    for _, obj in ipairs(root:GetDescendants()) do
        count(self, "compositeDiscoveryVisits")
        addEffect(self, state, obj)
    end
end

function Effects.new(workspace, records, diagnostics, paths, distanceEffects)
    local self = setmetatable({states={}, diagnostics=diagnostics, ownsPaths=not paths, distanceEffects=distanceEffects}, Effects)
    self.paths=paths or Paths.new(function() count(self,"compositePathEvents") end)
    for _, record in ipairs(records) do
        local state = {record=record, entries={}, active=false}
        self.states[record] = state
        self.paths:Add(record.modelPath,function(instance)
            bindRoot(self,state,instance and instance:IsA("Model") and instance or nil)
        end)
    end
    if self.ownsPaths then self.paths:Start(workspace) end
    return self
end

function Effects:ActualChanged(record)
    local state = self.states[record]
    if not state or not state.root then return end
    local active = activeFor(record, state.root)
    if state.active == active then return end
    state.active = active
    for obj, entry in pairs(state.entries) do
        count(self, "compositeEffectVisits")
        if entry.distanceOwned then self.distanceEffects:SetGeometry(obj,state,active)
        elseif active then restore(self, obj, entry) else hide(self, state, obj, entry) end
    end
end

function Effects:Destroy()
    if self.ownsPaths then self.paths:Destroy() end
    for _, state in pairs(self.states) do unbindRoot(self,state) end
    self.states = {}
end

return Effects
