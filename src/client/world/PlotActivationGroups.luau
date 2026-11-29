-- One spatial group per authored plot, shared by all its subscribed assets.
-- Owns only plot lifetimes and signals; the socket registry owns the index.
local World=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("world")
local Plot=require(World:WaitForChild("PlotVolumeContract"))
local Groups={}
Groups.__index=Groups

local function disconnect(list)
    for _,connection in ipairs(list) do connection:Disconnect() end
    table.clear(list)
end

function Groups.new(workspace,dirty,removed,ownerChanged)
    return setmetatable({workspace=workspace,dirty=dirty,removed=removed,ownerChanged=ownerChanged,byFolder={}},Groups)
end

function Groups:Acquire(folder,owner)
    local group=self.byFolder[folder]
    if not group then
        group={isPlot=true,id=Plot.Group,folder=folder,owners={},entries={},connections={},childNames={},volumeConnections={}}
        self.byFolder[folder]=group
        local function changed() if self.byFolder[folder]==group then self.dirty(group) end end
        local function identityChanged()
            changed()
            for model in pairs(group.owners) do self.ownerChanged(model) end
        end
        local function watchChild(child)
            if group.childNames[child] then return end
            group.childNames[child]=child:GetPropertyChangedSignal("Name"):Connect(changed)
        end
        for _,child in ipairs(folder:GetChildren()) do watchChild(child) end
        table.insert(group.connections,folder.ChildAdded:Connect(function(child) watchChild(child);changed() end))
        table.insert(group.connections,folder.ChildRemoved:Connect(function(child)
            local connection=group.childNames[child]
            if connection then connection:Disconnect();group.childNames[child]=nil end
            changed()
        end))
        table.insert(group.connections,folder:GetPropertyChangedSignal("Name"):Connect(identityChanged))
        table.insert(group.connections,folder.AncestryChanged:Connect(identityChanged))
        if folder.Parent then table.insert(group.connections,folder.Parent:GetPropertyChangedSignal("Name"):Connect(identityChanged)) end
        changed()
    end
    group.owners[owner]=true
    return group
end

function Groups:Release(group,owner)
    group.owners[owner]=nil
    if next(group.owners) then return end
    self.byFolder[group.folder]=nil
    disconnect(group.connections)
    disconnect(group.volumeConnections)
    for _,connection in pairs(group.childNames) do connection:Disconnect() end
    table.clear(group.childNames)
    self.removed(group)
end

function Groups:Frame(group)
    local volume=Plot.Volume(group.folder,self.workspace)
    if volume~=group.anchor then
        disconnect(group.volumeConnections)
        group.anchor=volume
        if volume then
            local function changed() if self.byFolder[group.folder]==group then self.dirty(group) end end
            table.insert(group.volumeConnections,volume:GetPropertyChangedSignal("CFrame"):Connect(changed))
            table.insert(group.volumeConnections,volume:GetPropertyChangedSignal("Size"):Connect(changed))
        end
    end
    if volume then return volume.CFrame,volume.Size end
    return nil
end

return Groups
