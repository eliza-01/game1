-- Canonical authored plot identity. Never infer ownership from distance or
-- derive plot geometry from a house pivot, scale, or asset definition.
local Plot = {}
Plot.Group = "$plot"

function Plot.FolderIndex(folder, workspace)
    if not folder or not folder:IsA("Folder") then return nil end
    local root = workspace:FindFirstChild("Plots")
    if not root or not root:IsA("Folder") or folder.Parent ~= root then return nil end
    local index = tonumber(folder.Name)
    if not index or index % 1 ~= 0 or index < 1 or index > 50 or folder.Name ~= string.format("%02d",index) then return nil end
    return index
end

function Plot.IsVolume(part, workspace)
    if not part:IsA("BasePart") then return false end
    local index = Plot.FolderIndex(part.Parent,workspace)
    return index ~= nil and (part.Name == string.format("plot_%02d_volume",index) or part.Name == string.format("plot_%d_volume",index))
end

function Plot.Volume(folder, workspace)
    local index = Plot.FolderIndex(folder,workspace)
    if not index then return nil end
    local name, short = string.format("plot_%02d_volume",index), string.format("plot_%d_volume",index)
    local found
    for _, child in ipairs(folder:GetChildren()) do
        if child.Name == name or child.Name == short then
            if found or not child:IsA("BasePart") then return nil end
            found = child
        end
    end
    return found
end

function Plot.OwnerFolder(owner, workspace, domain)
    if domain == "real_estate" then
        local houses = owner.Parent
        if not houses or not houses:IsA("Folder") or houses.Name ~= "Houses" then return nil end
        local folder = houses.Parent
        if Plot.FolderIndex(folder,workspace) then return folder end
        return nil
    end
    -- A location asset may explicitly belong to a plot via its hierarchy.
    -- Standalone assets must use an authored local activation volume.
    if domain == "location_assets" then
        local node = owner.Parent
        while node and node ~= workspace do
            if Plot.FolderIndex(node,workspace) then return node end
            node = node.Parent
        end
    end
    return nil
end

return table.freeze(Plot)
