-- Only the running DataModel owns this cleanup. Studio Edit retains all
-- authored Location/Monster/NPC markers, metadata, and editable geometry.
-- Must run before Shared waits; do not remove the other system folders.
local Workspace = game:GetService("Workspace")
local Service = {}
local started = false
local boundSystem, systemConnection

local function removeAuthoringRoot(instance: Instance)
    if instance.Name == "Game1Authoring" and instance:IsA("Folder")
        and (instance.Parent == Workspace or instance.Parent == boundSystem) then
        instance:Destroy()
    end
end

local function bindSystem(system)
    if system == boundSystem or system.Name ~= "system" or not system:IsA("Folder") then return end
    if systemConnection then systemConnection:Disconnect() end
    boundSystem = system
    systemConnection = system.ChildAdded:Connect(removeAuthoringRoot)
    for _, child in ipairs(system:GetChildren()) do removeAuthoringRoot(child) end
end

function Service.Start()
    if started then return end
    started = true
    Workspace.ChildAdded:Connect(removeAuthoringRoot) -- legacy saved Place safety
    Workspace.ChildAdded:Connect(bindSystem)
    Workspace.ChildRemoved:Connect(function(child)
        if child == boundSystem then
            if systemConnection then systemConnection:Disconnect(); systemConnection = nil end
            boundSystem = nil
        end
    end)
    for _, child in ipairs(Workspace:GetChildren()) do
        removeAuthoringRoot(child)
        bindSystem(child)
    end
end
return table.freeze(Service)
