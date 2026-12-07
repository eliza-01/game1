-- M778 explicit Studio Edit migration. Never invoked by Runtime bootstrap.
-- Change only the existing wrapper Name and Parent; preserve all children,
-- properties, attributes, animation hosts, joints and Instance references.
local Migration = {}

local function unique(parent, name)
    if not parent then return nil end
    local found
    for _, child in ipairs(parent:GetChildren()) do
        if child.Name == name then
            assert(not found, "M778 duplicate path: " .. child:GetFullName())
            found = child
        end
    end
    return found
end

local function folder(parent, name)
    local child = unique(parent, name)
    assert(not child or child:IsA("Folder"), "M778 expected Folder: " .. name)
    return child
end

local function names(key)
    assert(type(key) == "string" and key:match("^[a-z0-9][a-z0-9_]*$"), "invalid actor key")
    local species = key:gsub("_%d%d+$", "")
    local model = key
    if species == key then model = key .. "_01" end
    local variant = tonumber(model:match("_(%d+)$"))
    assert(variant and variant >= 1 and variant <= 999, "invalid model variant: " .. key)
    return species, model
end

local function checkModel(node, key, kind)
    local managed, attr = "Game1MonsterRig", "MonsterSlug"
    if kind == "npc" then managed, attr = "Game1NpcRig", "NpcSlug" end
    assert(node:IsA("Model") and node:GetAttribute(managed) == true and node:GetAttribute(attr) == key,
        "M778 unmanaged or mismatched template: " .. node:GetFullName())
    assert(tostring(node:GetAttribute("Game1ModelAssetId") or ""):match("^[1-9]%d*$"),
        "M778 template has no publication identity: " .. node:GetFullName())
end

function Migration.Plan(storage, registries)
    local plan = {}
    local targets = {}
    for _, kind in ipairs({"monster", "npc"}) do
        local repo = folder(storage, kind .. "s")
        local rows = assert(registries[kind], "M778 missing registry: " .. kind)
        for key, row in pairs(rows) do
            local species, model = names(key)
            local path = "ServerStorage." .. kind .. "s." .. species .. ".model." .. model
            assert(row.slug == key and row.speciesSlug == species and row.modelSlug == model
                and row.serverStoragePath == path, "M778 registry not updated: " .. key)
            assert(not targets[path], "M778 duplicate canonical model: " .. path)
            targets[path] = true
            local legacySpecies = folder(repo, key)
            local legacyContainer = folder(legacySpecies, "model")
            local legacy = unique(legacyContainer, key)
            local speciesFolder = folder(repo, species)
            local container = folder(speciesFolder, "model")
            local target = unique(container, model)
            assert(not legacy or not target or legacy == target, "M778 both old and new templates exist: " .. key)
            local source = legacy or target
            if source then checkModel(source, key, kind) end
            local state = "missing"
            if target then state = "current"
            elseif legacy then state = "move" end
            table.insert(plan, {kind=kind,key=key,species=species,model=model,path=path,state=state,
                source=source,oldParent=source and source.Parent,oldName=source and source.Name,
                legacySpecies=legacySpecies,legacyContainer=legacyContainer,
                stale=source and tostring(source:GetAttribute("Game1ModelAssetId")) ~= tostring(row.modelAssetId or ""),
                published=tostring(row.modelAssetId or "") ~= ""})
        end
    end
    table.sort(plan, function(a,b) return a.path < b.path end)
    return plan
end

function Migration.Execute(storage, registries, apply, createFolder)
    local plan = Migration.Plan(storage, registries)
    local counts = {move=0,current=0,missing=0,stale=0}
    for _, row in ipairs(plan) do
        counts[row.state] = counts[row.state] + 1
        if row.stale then counts.stale = counts.stale + 1 end
        local note = row.stale and " (publication differs; Sync after migration)" or ""
        if row.state == "missing" and row.published then note = " (published; Sync required)" end
        print("[M778] " .. row.state .. " " .. row.path .. note)
    end
    if not apply then return counts end
    local created, moved = {}, {}
    local function ensure(parent, name)
        local existing = folder(parent, name)
        if existing then return existing end
        local node = createFolder()
        node.Name = name
        table.insert(created, node)
        node.Parent = parent
        return node
    end
    local ok, err = pcall(function()
        for _, row in ipairs(plan) do
            if row.state == "move" then
                local repo = ensure(storage, row.kind .. "s")
                local target = ensure(ensure(repo, row.species), "model")
                assert(not unique(target, row.model), "M778 target occupied during migration: " .. row.path)
                assert(row.source.Parent == row.oldParent and row.source.Name == row.oldName, "M778 source changed")
                table.insert(moved, row)
                row.source.Name = row.model
                row.source.Parent = target
                assert(row.source:GetFullName() == row.path, "M778 destination mismatch")
            end
        end
        -- Re-run the same full preflight before committing the hierarchy.
        for _, row in ipairs(Migration.Plan(storage, registries)) do
            assert(row.state ~= "move", "M778 unfinished migration: " .. row.path)
        end
    end)
    if not ok then
        for i = #moved, 1, -1 do
            local row = moved[i]
            row.source.Parent = row.oldParent
            row.source.Name = row.oldName
        end
        for i = #created, 1, -1 do
            local node = created[i]
            if #node:GetChildren() == 0 then node:Destroy() end
        end
        error(err)
    end
    -- Only remove empty, unannotated legacy variant folders. Never touch
    -- other content (animation data, manual folders, tags or attributes).
    local function prune(node)
        if node and node.Parent and #node:GetChildren() == 0 and next(node:GetAttributes()) == nil and #node:GetTags() == 0 then
            node:Destroy()
        end
    end
    for _, row in ipairs(moved) do
        if row.key ~= row.species then
            prune(row.legacyContainer)
            prune(row.legacySpecies)
        end
    end
    return counts
end

function Migration.Run(apply)
    assert(not game:GetService("RunService"):IsRunning(), "M778 requires Studio Edit mode")
    assert(game:GetService("RunService"):IsStudio(), "M778 Studio only")
    assert(type(apply) == "boolean", "M778 use Run(false) for plan or Run(true) to apply")
    local shared = assert(game:GetService("ReplicatedStorage"):FindFirstChild("Game1Shared"), "M778 sync Rojo first")
    -- Fresh registry copies avoid a stale Command Bar require cache.
    local function fresh(source)
        local copy = source:Clone()
        copy.Name = source.Name .. "_M778_ReadOnly"
        copy.Parent = source.Parent
        local ok, value = pcall(require, copy)
        copy:Destroy()
        assert(ok, value)
        return value
    end
    local registries = {monster=fresh(shared.monster.MonsterRegistry).monsters,
        npc=fresh(shared.npc.NpcRegistry).npcs}
    local counts = Migration.Execute(game:GetService("ServerStorage"), registries, apply, function() return Instance.new("Folder") end)
    print(string.format("[M778] %s move=%d current=%d missing=%d stale=%d", apply and "APPLIED" or "PLAN", counts.move, counts.current, counts.missing, counts.stale))
    return counts
end

return Migration
