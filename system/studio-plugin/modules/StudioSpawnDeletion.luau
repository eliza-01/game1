-- Stage only owned markers of the exact zone. No asset / gameplay objects are touched.
local Deletion = {}

function Deletion.finish(staged, committed)
    for _, entry in ipairs(staged.entries) do
        if committed then
            entry.marker:Destroy()
        else
            entry.marker.Parent = entry.parent
        end
    end
end

function Deletion.stage(folder, data)
    assert(folder and folder:IsA("Folder"), "Spawn marker folder missing; restore markers in Studio")
    local id = tostring(data.spawnId or "")
    assert(id:match("^spawn%-%w[%w%-]+$"), "Invalid spawn ID")
    local staged = {entries = {}, markerCount = 0}
    for _, child in ipairs(folder:GetChildren()) do
        local registered = child:GetAttribute("SpawnId") == id
        local preview = child:GetAttribute("PreviewForSpawnId") == id
        if registered or preview then
            assert(child:IsA("Model") and child:GetAttribute("Game1MonsterSpawnMarker") == true
                and child:GetAttribute("EntityKind") == "monster", "Spawn marker ownership mismatch")
            assert(child:GetAttribute("PlaceId") == data.placeId and child:GetAttribute("MapKey") == data.mapKey,
                "Spawn marker Place/map mismatch")
            if registered then staged.markerCount = staged.markerCount + 1 end
            table.insert(staged.entries, {marker = child, parent = folder})
        end
    end
    assert(staged.markerCount > 0, "Registered marker missing; restore markers in Studio")
    local ok, err = pcall(function()
        for _, entry in ipairs(staged.entries) do entry.marker.Parent = nil end
    end)
    if not ok then
        Deletion.finish(staged, false)
        error(err)
    end
    return staged
end

return Deletion
