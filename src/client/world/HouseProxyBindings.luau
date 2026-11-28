-- One owner of cached live proxy identity and visual property subscriptions.
-- No distance policy, global scene scan, or per-object scheduler.
local Bindings = {}
Bindings.__index = Bindings
function Bindings.new(paths, changed)
    return setmetatable({paths=paths, changed=changed, proxies={}, connections={}, dirty={}, moving={}, settling={}}, Bindings)
end
function Bindings:Register(record)
    local path={}
    for _,name in ipairs(record.path) do path[#path+1]=name end
    for _,name in ipairs(record.spec.path) do path[#path+1]=name end
    self.paths:Add(path,function(instance)
        local proxy=instance and instance:IsA("Part") and instance or nil
        if self.proxies[record]==proxy then return end
        self:Unwatch(record)
        self.proxies[record]=proxy
        if self.diagnostics and self.diagnostics.enabled then self.diagnostics:Add("proxyRebinds") end
        self.changed(record)
        if record.part then self:Watch(record) end
    end)
end
function Bindings:Get(record) return self.proxies[record] end
function Bindings:Unwatch(record)
    for _,connection in ipairs(self.connections[record] or {}) do connection:Disconnect() end
    self.connections[record]=nil
    self.moving[record]=nil
    self.settling[record]=nil
    self.dirty[record]=nil
end
function Bindings:Watch(record)
    self:Unwatch(record)
    self.dirty[record]=true
    local proxy=self.proxies[record]
    if not proxy then return end
    local connections={}
    self.connections[record]=connections
    local function dirty()
        if self.connections[record]==connections then self.dirty[record]=true end
    end
    for _,property in ipairs({"CFrame","Color","Material"}) do
        connections[#connections+1]=proxy:GetPropertyChangedSignal(property):Connect(dirty)
    end
    -- Anchored door tween uses the server's existing movement attribute.
    -- Property notifications also catch a late final replicated CFrame.
    if record.spec.moving then
        local assembly=proxy.Parent
        while assembly and assembly.Name~="DoorAssembly" do assembly=assembly.Parent end
        if assembly then
            local function motion()
                if self.connections[record]~=connections then return end
                local moving=assembly:GetAttribute("Game1DoorMoving")==true
                if self.moving[record] and not moving then self.settling[record]=os.clock()+0.25 end
                if moving then self.settling[record]=nil end
                self.moving[record]=moving and true or nil
                dirty()
            end
            connections[#connections+1]=assembly:GetAttributeChangedSignal("Game1DoorMoving"):Connect(motion)
            motion()
        end
    end
end
function Bindings:Flush(refresh,owner)
    local d=self.diagnostics
    local capture=d and d.enabled
    local active=0
    for record in pairs(self.dirty) do
        self.dirty[record]=nil
        if not self.moving[record] and not self.settling[record] then
            refresh(owner,record)
            if capture then d:Add("dirtyProxyRefreshes") end
        end
    end
    for record in pairs(self.moving) do
        refresh(owner,record)
        active=active+1
    end
    if capture then d:Add("movingProxyRefreshes",active); d:Peak("movingActive",active) end
    if next(self.settling) then
        local now=os.clock()
        for record,deadline in pairs(self.settling) do
            refresh(owner,record)
            if capture then d:Add("settlingProxyRefreshes") end
            if now>=deadline then self.settling[record]=nil end
        end
    end
end
function Bindings:ActiveCount()
    local count=0
    for _ in pairs(self.moving) do count=count+1 end
    return count
end
function Bindings:Destroy()
    for record in pairs(self.connections) do self:Unwatch(record) end
    self.proxies,self.dirty,self.moving,self.settling={},{},{},{}
end
return Bindings
