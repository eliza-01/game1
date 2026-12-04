-- One Workspace path contract shared by Runtime and the local Studio plugins.
-- Legacy roots are read-only during migration; all new folders are canonical.
local Folders = {}
local names = {"Game1Authoring", "Game1CharacterTestStands", "Game1DecoAssets", "Game1LandscapeDecor", "Game1RescueRoutes"}
local function named(parent, name)
    if not parent then return nil end
    local found
    for _, child in ipairs(parent:GetChildren()) do
        if child.Name == name then
            assert(not found, "Duplicate folder: " .. parent:GetFullName() .. "." .. name)
            assert(child:IsA("Folder"), child:GetFullName() .. " must be a Folder")
            found = child
        end
    end
    return found
end

function Folders.Find(world, name)
    local system = world:FindFirstChild("system")
    local current = system and system:IsA("Folder") and system:FindFirstChild(name)
    if current and current:IsA("Folder") then return current end
    -- Transitional read for an older saved Place. No writer creates this path.
    local legacy = world:FindFirstChild(name)
    if legacy and legacy:IsA("Folder") then return legacy end
    return nil
end

-- Validate ALL five names before changing ANY object. Never merge duplicates:
-- folder attributes and references to the folder itself could otherwise be lost.
function Folders.Plan(world)
    local system = named(world, "system")
    local moves = {}
    for _, name in ipairs(names) do
        local old, new = named(world, name), named(system, name)
        assert(not (old and new), "Migration conflict: Workspace." .. name .. " and Workspace.system." .. name .. " both exist; resolve manually")
        if old then table.insert(moves, old) end
    end
    return system, moves
end

local function createSystem(world)
    local system = Instance.new("Folder")
    system.Name = "system"
    system.Parent = world
    return system
end

function Folders.Migrate(world)
    local system, moves = Folders.Plan(world)
    if #moves == 0 then return 0 end
    system = system or createSystem(world)
    for _, folder in ipairs(moves) do folder.Parent = system end
    return #moves
end

function Folders.Ensure(world, name)
    local system, moves = Folders.Plan(world)
    assert(#moves == 0, "Migrate system in Edit Command Bar first; see M757 workflow")
    system = system or createSystem(world)
    local folder = named(system, name)
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = name
        folder.Parent = system
    end
    return folder
end

-- Root may replicate late. Listen only to direct children of Workspace/system,
-- not every descendant added by streaming. Consumers own their folder bindings.
function Folders.Watch(world, name, changed)
    local current, watchedSystem, added, removed
    local function refresh()
        local system = world:FindFirstChild("system")
        if system ~= watchedSystem then
            if added then added:Disconnect(); removed:Disconnect(); added, removed = nil, nil end
            watchedSystem = system
            if system and system:IsA("Folder") then
                added = system.ChildAdded:Connect(function(child) if child.Name == name then task.defer(refresh) end end)
                removed = system.ChildRemoved:Connect(function(child) if child.Name == name then task.defer(refresh) end end)
            end
        end
        local found = Folders.Find(world, name)
        if found ~= current then current = found; changed(found) end
    end
    world.ChildAdded:Connect(function(child) if child.Name == "system" or child.Name == name then task.defer(refresh) end end)
    world.ChildRemoved:Connect(function(child) if child.Name == "system" or child.Name == name then task.defer(refresh) end end)
    refresh()
end
return table.freeze(Folders)
