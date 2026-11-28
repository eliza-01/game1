local Paths = {}
Paths.__index = Paths
local function node() return {children={}, callbacks={}} end
local bind
local function unbind(branch)
    if not branch.instance then return end
    if branch.added then branch.added:Disconnect(); branch.added=nil end
    if branch.removed then branch.removed:Disconnect(); branch.removed=nil end
    branch.instance=nil
    for _, child in pairs(branch.children) do unbind(child) end
    for _, callback in ipairs(branch.callbacks) do callback(nil) end
end
bind=function(branch, instance, onEvent)
    if branch.instance==instance then return end
    unbind(branch)
    if not instance then return end
    branch.instance=instance
    for _, callback in ipairs(branch.callbacks) do callback(instance) end
    if next(branch.children)==nil then return end
    local function changed(child)
        if branch.instance~=instance then return end
        local target=branch.children[child.Name]
        if not target then return end
        if onEvent then onEvent() end
        bind(target,instance:FindFirstChild(child.Name),onEvent)
    end
    branch.added=instance.ChildAdded:Connect(changed)
    branch.removed=instance.ChildRemoved:Connect(changed)
    for name,target in pairs(branch.children) do bind(target,instance:FindFirstChild(name),onEvent) end
end
function Paths.new(onEvent)
    return setmetatable({tree=node(),onEvent=onEvent},Paths)
end
-- All immutable paths registered before Start; callbacks receive identity changes only.
function Paths:Add(path,callback)
    assert(not self.started)
    local branch=self.tree
    for _,name in ipairs(path) do
        if not branch.children[name] then branch.children[name]=node() end
        branch=branch.children[name]
    end
    branch.callbacks[#branch.callbacks+1]=callback
end
function Paths:Start(root)
    assert(not self.started)
    self.started=true
    bind(self.tree,root,self.onEvent)
end
function Paths:Destroy()
    unbind(self.tree)
    self.tree=node()
end
return Paths
