-- Edit-mode migration of non-deforming houseplant markers. Raw cloud asset
-- manifests retain their original names; gameplay consumes canonical names only.
local Targets = require(script.Parent.StudioRealEstatePlacedTargets)
local Migration = {}

function Migration.NewName(name)
    local digits = name:match("^houseplant_(%d+)$")
    local index = tonumber(digits)
    if index and index >= 1 and index <= 15 then
        return string.format("houseplant_%02d_socket", index)
    end
    return nil
end

function Migration.HasLegacy(owner)
    for _, node in ipairs(owner:GetDescendants()) do
        if node:IsA("Bone") and Migration.NewName(node.Name) then return true end
    end
    return false
end

function Migration.Plan(owners)
    local changes = {}
    for _, owner in ipairs(owners) do
        local names = {}
        for _, node in ipairs(owner:GetDescendants()) do
            if node:IsA("Attachment") then
                local target = Migration.NewName(node.Name)
                local canonical = target or node.Name
                if canonical:match("^houseplant_%d%d_socket$") then
                    assert(not names[canonical], owner:GetFullName() .. ": duplicate plant socket " .. canonical)
                    names[canonical] = true
                end
                if target then
                    -- Rename only the invisible technical carrier's marker.
                    -- Do not risk changing skinning on a visible legacy mesh.
                    local parent = node.Parent
                    while parent and parent:IsA("Bone") do parent = parent.Parent end
                    assert(node:IsA("Bone") and parent and parent:IsA("MeshPart")
                        and parent.Name == "rig_carrier" and parent:GetAttribute("Game1HouseRigCarrier") == true,
                        owner:GetFullName() .. ": old plant marker outside technical rig_carrier; rename in Blender and Sync")
                    table.insert(changes, {node=node, before=node.Name, after=target})
                end
            end
        end
    end
    return changes
end

function Migration.Apply(changes)
    for _, row in ipairs(changes) do
        assert(row.node.Parent and row.node.Name == row.before, "Plant socket migration plan changed; retry")
    end
    local applied = {}
    local ok, problem = pcall(function()
        for _, row in ipairs(changes) do
            row.node.Name = row.after
            table.insert(applied, row)
        end
    end)
    if not ok then
        for _, row in ipairs(applied) do row.node.Name = row.before end
        error(problem)
    end
    return #changes
end

function Migration.Normalize(owner)
    return Migration.Apply(Migration.Plan({owner}))
end

function Migration.AssetOwners(slug, serverStorage)
    local owners = Targets.List(slug)
    local estate = serverStorage:FindFirstChild("real_estate")
    local folder = estate and estate:FindFirstChild(slug)
    local models = folder and folder:FindFirstChild("model")
    local template = models and models:FindFirstChild(slug)
    if template then
        assert(template:IsA("Model") and template:GetAttribute("Game1RealEstateSlug") == slug,
            "ServerStorage house template identity mismatch; Sync entire house first")
        table.insert(owners, template)
    end
    return owners
end

return table.freeze(Migration)
