-- One explicit diagnostic session. No world subscriptions or scans while OFF.
local Workspace=game:GetService("Workspace")
local Identity=require(script.Parent:WaitForChild("AppearanceDebugIdentity"))
local Layer=require(script.Parent:WaitForChild("AppearanceDebugOverrides"))
local Session={}
Session.__index=Session
local function supported(node)
    return (node:IsA("BasePart") and not node:IsA("Terrain")) or node:IsA("SpecialMesh") or node:IsA("Decal") or node:IsA("Texture")
end
function Session.new()
    return setmetatable({enabled=false,records={},groups={},restored=setmetatable({}, {__mode="k"}),connections={},pending={},waiting={},ordinals=setmetatable({}, {__mode="k"}),nextOrdinal=0,generation=0,errors=0},Session)
end
function Session:_error(message)
    self.errors+=1
    if self.errors<=8 then warn("[game1][appearance-debug] "..tostring(message)) end
end
function Session:_unwait(node)
    local connections=self.waiting[node]
    if not connections then return end
    self.waiting[node]=nil
    for _,connection in ipairs(connections) do connection:Disconnect() end
end
function Session:_forget(node,destroying)
    self:_unwait(node)
    local row=self.records[node]
    if not row then return end
    self.records[node]=nil
    for _,connection in ipairs(row.connections or {}) do connection:Disconnect() end
    local ok,err=pcall(Layer.Restore,node,destroying)
    if not ok then self:_error(err) end
end
function Session:_observe(node)
    if not self.enabled or not supported(node) or not node:IsDescendantOf(Workspace) then return end
    local group,key,label=Identity.Resolve(node,Workspace)
    if self.groups[group] or self.restored[key] then self:_forget(node,false);return end
    local existing=self.records[node]
    if existing then
        -- Reparent/late metadata: update the logical owner, not the source snapshot.
        if not self.ordinals[key] then self.nextOrdinal+=1;self.ordinals[key]=self.nextOrdinal end
        existing.group,existing.key,existing.label,existing.ordinal=group,key,label,self.ordinals[key]
        return
    end
    -- Fully transparent technical colliders/proxies are not rendered. Leave
    -- their physics and material untouched unless they become visible later.
    if node:IsA("BasePart") and node.Transparency>=1 then
        if not self.waiting[node] then
            self.waiting[node]={node:GetPropertyChangedSignal("Transparency"):Connect(function() self:_queue(node) end),
                node.Destroying:Connect(function() self:_unwait(node) end),
                node.AncestryChanged:Connect(function() self:_queue(node) end)}
        end
        return
    end
    self:_unwait(node)
    if not self.ordinals[key] then self.nextOrdinal+=1;self.ordinals[key]=self.nextOrdinal end
    local row={group=group,key=key,label=label,ordinal=self.ordinals[key]}
    self.records[node]=row
    row.connections={node.Destroying:Connect(function() self:_forget(node,true) end),
        node.AncestryChanged:Connect(function() self:_queue(node) end)}
    local ok,err=pcall(Layer.Apply,node)
    if not ok then self:_error(err); self:_forget(node,false) end
end
function Session:_queue(node)
    if not self.enabled or not supported(node) then return end
    self.pending[node]=true
    if self.scheduled then return end
    self.scheduled=true
    local generation=self.generation
    task.defer(function()
        if generation~=self.generation then return end
        self.scheduled=false
        local pending=self.pending;self.pending={}
        for object in pairs(pending) do
            if object:IsDescendantOf(Workspace) then self:_observe(object)
            else self:_forget(object,false) end
        end
    end)
end
function Session:Start()
    if self.enabled then return end
    self.enabled=true;self.errors=0
    self.connections={Workspace.DescendantAdded:Connect(function(node) self:_queue(node) end),
        Workspace.DescendantRemoving:Connect(function(node) self:_queue(node) end)}
    for _,node in ipairs(Workspace:GetDescendants()) do self:_observe(node) end
end
function Session:Stop()
    self.enabled=false;self.generation+=1;self.pending={};self.scheduled=false
    for _,connection in ipairs(self.connections) do connection:Disconnect() end
    self.connections={}
    for node in pairs(self.records) do self:_forget(node,false) end
    for node in pairs(self.waiting) do self:_unwait(node) end
    table.clear(self.groups);table.clear(self.restored);table.clear(self.ordinals);self.nextOrdinal=0
end
function Session:RestoreGroup(group)
    self.groups[group]=true
    for node,row in pairs(self.records) do if row.group==group then self:_forget(node,false) end end
    for node in pairs(self.waiting) do if Identity.Resolve(node,Workspace)==group then self:_unwait(node) end end
end
function Session:RestoreModel(key)
    self.restored[key]=true
    for node,row in pairs(self.records) do if row.key==key then self:_forget(node,false) end end
    for node in pairs(self.waiting) do local _,owner=Identity.Resolve(node,Workspace);if owner==key then self:_unwait(node) end end
end
function Session:Rows()
    -- Boundary-only reconciliation, no new world scan.
    for node in pairs(self.records) do
        if node:IsDescendantOf(Workspace) then self:_observe(node) else self:_forget(node,false) end
    end
    local groups,byGroup={},{}
    local parts=0
    for _,row in pairs(self.records) do
        local group=byGroup[row.group]
        if not group then group={name=row.group,models={},keys={}};byGroup[row.group]=group;table.insert(groups,group) end
        if not group.keys[row.key] then
            local model={key=row.key,label=row.label,ordinal=row.ordinal};group.keys[row.key]=model;table.insert(group.models,model)
        end
        parts+=1
    end
    for _,group in ipairs(groups) do table.sort(group.models,function(a,b) if a.label==b.label then return a.ordinal<b.ordinal end;return a.label<b.label end) end
    table.sort(groups,function(a,b) return a.name<b.name end)
    return groups,parts
end
return table.freeze(Session)
