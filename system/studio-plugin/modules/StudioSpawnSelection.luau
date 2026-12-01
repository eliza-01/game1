-- Read-only lookup for Database Show. Never creates, restores or edits markers.
local SpawnSelection = {}

function SpawnSelection.find(folder, data)
    assert(folder and folder:IsA("Folder"), "Spawn marker folder missing; restore markers in Studio")
    local id = tostring(data.spawnId or "")
    assert(id:match("^spawn%-%w[%w%-]+$"), "Invalid spawn ID")
    local marker = nil
    for _, child in ipairs(folder:GetChildren()) do
        if child:GetAttribute("SpawnId") == id then
            assert(not marker, "Duplicate spawn markers; restore markers in Studio")
            assert(child:IsA("Model") and child:GetAttribute("Game1MonsterSpawnMarker") == true
                and child:GetAttribute("EntityKind") == "monster" and child:GetAttribute("SpawnState") == "registered",
                "Spawn marker ownership mismatch")
            assert(child:GetAttribute("PlaceId") == data.placeId and child:GetAttribute("MapKey") == data.mapKey,
                "Spawn marker Place/map mismatch")
            marker = child
        end
    end
    assert(marker, "Registered marker missing; restore markers in Studio")
    return marker
end

function SpawnSelection.focus(marker, selection, camera, fitRadius)
    local root = marker.PrimaryPart
    if fitRadius then
        assert(root and root:IsA("BasePart"), "Spawn marker Point missing; restore markers in Studio")
        assert(camera, "Studio camera unavailable")
    end
    if root and camera then
        local scale = 1
        if fitRadius then
            scale = math.max(1, (tonumber(marker:GetAttribute("SpawnRadius")) or 0) / 4)
        end
        camera.CFrame = CFrame.lookAt(root.Position + Vector3.new(9, 7, 9) * scale, root.Position)
        if fitRadius then camera.Focus = CFrame.new(root.Position) end
    end
    selection:Set({marker})
end

return SpawnSelection
