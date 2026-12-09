local SystemFolders = require(script.Parent.WorkspaceSystemFolders)
local Primitive = require(script.Parent.StudioPrimitiveGeometry)
-- Volumetric Zone authoring commands for game1 Asset Manager.
return function(Context)
    local HttpService = Context.HttpService
    local Selection = Context.Selection
    local Workspace = Context.Workspace
    local BRIDGE_URL = Context.BRIDGE_URL
    local BRIDGE_TOKEN = Context.BRIDGE_TOKEN

    local AUTHORING_ROOT = "Game1Authoring"
    local LOCATION_FOLDER = "Locations"

    local function postResult(payload: any)
        local response = HttpService:RequestAsync({
            Url = BRIDGE_URL .. "/location-authoring-result",
            Method = "POST",
            Headers = {
                ["X-Game1-Token"] = BRIDGE_TOKEN,
                ["Content-Type"] = "application/json",
            },
            Body = HttpService:JSONEncode(payload),
        })
        if not response.Success then
            error("game1 Location authoring result bridge rejected response: " .. tostring(response.StatusCode) .. " " .. tostring(response.Body))
        end
    end

    local function locationFolder(): Folder
        local root = SystemFolders.Ensure(Workspace, AUTHORING_ROOT)
        root:SetAttribute("Game1Authoring", true)
        local folder = root:FindFirstChild(LOCATION_FOLDER)
        if folder and not folder:IsA("Folder") then
            error(root:GetFullName() .. "." .. LOCATION_FOLDER .. " exists but is not a Folder")
        end
        if not folder then
            folder = Instance.new("Folder")
            folder.Name = LOCATION_FOLDER
            folder.Parent = root
        end
        return folder :: Folder
    end

    local function findLocationMarker(locationId: string): Model?
        local root = SystemFolders.Find(Workspace, AUTHORING_ROOT)
        local folder = root and root:FindFirstChild(LOCATION_FOLDER)
        if not folder then
            return nil
        end
        for _, child in ipairs(folder:GetChildren()) do
            if child:IsA("Model") and child:GetAttribute("Game1LocationMarker") == true
                and tostring(child:GetAttribute("LocationId") or "") == locationId then
                return child
            end
        end
        return nil
    end

    local function safeName(value: any): string
        local name = tostring(value or "Location"):gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
        return name ~= "" and name or "Location"
    end

    local function markerName(data: any): string
        local shortId = tostring(data.locationId or "location"):gsub("^location%-", ""):sub(1, 8)
        return string.format("%s_%s", safeName(data.name), shortId)
    end

    local function addLabel(marker: Model, adornee: BasePart, data: any)
        local billboard = Instance.new("BillboardGui")
        billboard.Name = "Label"
        billboard.Adornee = adornee
        billboard.AlwaysOnTop = true
        billboard.LightInfluence = 0
        billboard.Size = UDim2.fromOffset(260, 52)
        billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.4, 0)
        billboard.Parent = marker

        local text = Instance.new("TextLabel")
        text.BackgroundColor3 = Color3.fromRGB(17, 22, 30)
        text.BackgroundTransparency = 0.1
        text.BorderSizePixel = 0
        text.Size = UDim2.fromScale(1, 1)
        text.Font = Enum.Font.GothamSemibold
        text.TextColor3 = Color3.fromRGB(246, 248, 251)
        text.TextSize = 14
        text.TextWrapped = true
        text.Text = string.format("%s\nZone", tostring(data.name or "Zone"))
        text.Parent = billboard

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 7)
        corner.Parent = text
    end

    local function clearCopies(locationId: string, folder: Folder)
        local removed = 0
        for _, child in ipairs(folder:GetChildren()) do
            if child:IsA("Model") and child:GetAttribute("Game1LocationMarker") == true
                and (tostring(child:GetAttribute("LocationId") or "") == locationId
                    or tostring(child:GetAttribute("PreviewForLocationId") or "") == locationId) then
                child:Destroy()
                removed += 1
            end
        end
        return removed
    end

    local function createLocationMarker(data: any): Model
        local id = tostring(data.locationId or "")
        assert(id:match("^location%-%w[%w%-]+$"), "Invalid zone ID")
        local values = data.parts
        assert(type(values) == "table" and #values >= 1 and #values <= 256, "Expected 1..256 volume Parts")
        local marker = Instance.new("Model")
        marker.Name = markerName(data)
        marker:SetAttribute("Game1LocationMarker", true)
        marker:SetAttribute("LocationId", id)
        marker:SetAttribute("LocationName", tostring(data.name or "Zone"))
        marker:SetAttribute("PlaceId", tonumber(data.placeId) or game.PlaceId)
        local ok, err = pcall(function()
            for i, recipe in ipairs(values) do
                assert(type(recipe.size) == "table" and #recipe.size == 3 and type(recipe.worldCFrame) == "table" and #recipe.worldCFrame == 12, "Invalid volume recipe")
                for _, dim in ipairs(recipe.size) do assert(type(dim) == "number" and dim > 0.001 and dim <= 4096, "Invalid volume size") end
                for _, value in ipairs(recipe.worldCFrame) do assert(type(value) == "number" and value == value and math.abs(value) <= 1000000, "Invalid volume frame") end
                local item = Primitive.Create(recipe.shape)
                item.Parent = marker
                item.Name = string.format("Volume_%03d", i)
                item:SetAttribute("Game1ZoneVolume", true)
                item.Size = Vector3.new(table.unpack(recipe.size))
                item.CFrame = CFrame.new(table.unpack(recipe.worldCFrame))
                item.Anchored = true
                item.CanCollide = false
                item.CanTouch = false
                item.CanQuery = false
                item.CastShadow = false
                item.Color = Color3.fromRGB(66, 214, 177)
                item.Material = Enum.Material.SmoothPlastic
                item.Transparency = 0.78
                if i == 1 then marker.PrimaryPart = item; addLabel(marker, item, data) end
            end
            local folder = locationFolder()
            clearCopies(id, folder)
            marker.Parent = folder
        end)
        if not ok then marker:Destroy(); error(err) end
        return marker
    end

    local function captureResult(data: any)
        local picked = Selection:Get()
        assert(#picked >= 1 and #picked <= 256, "Select 1..256 primitive Parts in Workspace")
        local parts = {}
        for _, item in ipairs(picked) do
            assert(item:IsA("BasePart") and item:IsDescendantOf(Workspace), "Select primitive Parts in Workspace, not Models or Folders")
            local camera = Workspace.CurrentCamera
            assert(not camera or not item:IsDescendantOf(camera), "Cannot capture Camera Parts")
            local shape = Primitive.ShapeOf(item)
            local cursor = item.Parent
            while cursor and cursor ~= Workspace do
                if cursor:GetAttribute("Game1LocationMarker") == true then
                    assert(item:GetAttribute("Game1ZoneVolume") == true and cursor:GetAttribute("LocationId") == data.locationId, "Cannot capture another zone or old polygon markers")
                end
                assert(cursor:GetAttribute("Game1MonsterSpawnMarker") ~= true and cursor:GetAttribute("Game1NpcSpawnMarker") ~= true, "Cannot capture actor spawn markers")
                assert(cursor.Name ~= "__Game1LocationCollisionPreview" and cursor.Name ~= "__Game1HouseCollisionPreview", "Cannot capture collision previews")
                cursor = cursor.Parent
            end
            assert(item:GetAttribute("Game1LocationCollisionOwned") ~= true and item:GetAttribute("Game1HouseCollisionOwned") ~= true, "Select original Parts, not generated asset collisions")
            table.insert(parts, {shape = shape, size = {item.Size.X, item.Size.Y, item.Size.Z}, worldCFrame = {item.CFrame:GetComponents()}})
        end
        return {parts = parts, captured = true, placeId = game.PlaceId}
    end

    local function validatePlace(data: any)
        local expectedPlaceId = tonumber(data.placeId) or 0
        if expectedPlaceId > 0 and expectedPlaceId ~= game.PlaceId then
            error(string.format("Open PlaceId %d does not match Location PlaceId %d", game.PlaceId, expectedPlaceId))
        end
    end

    local function handle(data: any)
        local payload = {
            schemaVersion = 2,
            project = "game1",
            command = "location-authoring",
            action = tostring(data.action or ""),
            operationId = tostring(data.operationId or ""),
            locationId = tostring(data.locationId or ""),
            placeId = game.PlaceId,
            placeName = game.Name,
        }

        local ok, resultOrError = xpcall(function()
            if tostring(data.project or "") ~= "game1" or tonumber(data.schemaVersion) ~= 2 then
                error("invalid game1 Location command")
            end
            validatePlace(data)
            local action = tostring(data.action or "")
            if action ~= "sync" and not payload.locationId:match("^location%-%w[%w%-]+$") then
                error("Location command has invalid locationId")
            end
            if action == "capture" then
                return captureResult(data)
            elseif action == "upsert" then
                local marker = createLocationMarker(data)
                Selection:Set({marker})
                return { markerPath = marker:GetFullName(), synchronized = true }
            elseif action == "select" then
                local marker = findLocationMarker(tostring(data.locationId or ""))
                if not marker then
                    error("Registered Location marker was not found in Studio")
                end
                local volumes = {}
                for _, child in ipairs(marker:GetChildren()) do
                    if child:IsA("BasePart") and child:GetAttribute("Game1ZoneVolume") == true then table.insert(volumes, child) end
                end
                Selection:Set(#volumes > 0 and volumes or {marker})
                local center, size = marker:GetBoundingBox()
                local camera = Workspace.CurrentCamera
                if camera then
                    local distance = math.max(18, size.Magnitude * 0.75)
                    camera.CFrame = CFrame.lookAt(center.Position + Vector3.new(1, 0.8, 1) * distance, center.Position)
                end
                return { markerPath = marker:GetFullName(), synchronized = true }
            elseif action == "delete" then
                local system, moves = SystemFolders.Plan(Workspace)
                assert(#moves == 0, "Migrate system in Edit Command Bar first; see M757 workflow")
                local root = system and system:FindFirstChild(AUTHORING_ROOT)
                local folder = root and root:FindFirstChild(LOCATION_FOLDER)
                -- Deleting an already absent marker is safe and idempotent. Do not create folders.
                local removed = 0
                if folder then
                    assert(folder:IsA("Folder"), "Location marker container must be a Folder")
                    removed = clearCopies(tostring(data.locationId or ""), folder)
                end
                return { deleted = removed > 0, removed = removed, synchronized = true }
            elseif action == "sync" then
                local folder = locationFolder()
                local created = 0
                local skipped = 0
                local syncedLocationIds = {}
                local synced = {}
                -- Restore valid records first. A failed upsert must not wipe unrelated markers.
                for _, record in ipairs(typeof(data.records) == "table" and data.records or {}) do
                    local recordPlaceId = tonumber(record.placeId) or 0
                    if recordPlaceId == 0 or recordPlaceId == game.PlaceId then
                        createLocationMarker(record)
                        created += 1
                        local id = tostring(record.locationId or "")
                        synced[id] = true
                        table.insert(syncedLocationIds, id)
                    else
                        skipped += 1
                    end
                end
                for _, child in ipairs(folder:GetChildren()) do
                    if child:IsA("Model") and child:GetAttribute("Game1LocationMarker") == true then
                        local markerPlaceId = tonumber(child:GetAttribute("PlaceId")) or 0
                        if markerPlaceId == 0 or markerPlaceId == game.PlaceId then
                            if not synced[tostring(child:GetAttribute("LocationId") or "")]
                                or child:GetAttribute("PreviewForLocationId") ~= nil then
                                child:Destroy()
                            end
                        end
                    end
                end
                return {
                    synchronized = true,
                    created = created,
                    skipped = skipped,
                    syncedLocationIds = syncedLocationIds,
                }
            end
            error("Unsupported Location action: " .. action)
        end, debug.traceback)

        if ok then
            for key, value in pairs(resultOrError) do
                payload[key] = value
            end
        else
            payload.error = tostring(resultOrError)
        end

        if payload.error then
            warn("[game1][zones] " .. payload.action .. " failed: " .. payload.error)
        else
            print("[game1][zones] " .. payload.action .. " complete · " .. payload.locationId)
        end
        local postOk, postError = pcall(postResult, payload)
        if not postOk then
            warn("[game1 plugin] failed to report Location result: " .. tostring(postError))
        end
    end

    return {
        handle = handle,
    }
end
