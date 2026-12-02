-- Monster/NPC authored spawn commands and lightweight Studio marker placement.
-- Both kinds intentionally share marker lifecycle; NPC preview gesture remains in NpcSpawnPlacement.
local NpcSpawnPreview = require(script.Parent.NpcSpawnPreview)
local NpcSpawnPlacement = require(script.Parent.NpcSpawnPlacement)
local SpawnDeletion = require(script.Parent.StudioSpawnDeletion)
local SpawnSelection = require(script.Parent.StudioSpawnSelection)

return function(services)
    local plugin = services.plugin
    local HttpService = services.HttpService
    local Selection = services.Selection
    local ServerStorage = services.ServerStorage
    local UserInputService = services.UserInputService
    local Workspace = services.Workspace
    local BRIDGE_URL = services.bridgeUrl
    local BRIDGE_TOKEN = services.bridgeToken

    local MONSTER_SPAWN_AUTHORING_ROOT = "Game1Authoring"
    local MONSTER_SPAWN_MARKER_FOLDER = "MonsterSpawns"
    local monsterDraftMarker = nil

    local function postMonsterSpawnResult(payload: any)
        local response = HttpService:RequestAsync({
            Url = BRIDGE_URL .. "/monster-spawn-result",
            Method = "POST",
            Headers = {
                ["X-Game1-Token"] = BRIDGE_TOKEN,
                ["Content-Type"] = "application/json",
            },
            Body = HttpService:JSONEncode(payload),
        })
        if not response.Success then
            error("game1 Monster Spawn result bridge rejected response: " .. tostring(response.StatusCode))
        end
    end

    -- Only needed when the commit acknowledgement is lost. The saved manifest is authoritative.
    local function deletionCommitted(spawnId: string): boolean?
        local ok, response = pcall(HttpService.RequestAsync, HttpService, {
            Url = services.agentBaseUrl .. "/api/monster-spawns/catalog", Method = "GET",
            Headers = { ["X-Control-Token"] = services.agentToken },
        })
        if not ok or not response.Success then return nil end
        local decoded, catalog = pcall(HttpService.JSONDecode, HttpService, response.Body)
        if not decoded or type(catalog) ~= "table" or type(catalog.records) ~= "table" then return nil end
        for _, record in ipairs(catalog.records) do
            if record.spawnId == spawnId then return false end
        end
        return true
    end

    local function monsterSpawnMarkerFolder(kind: string?): Folder
        local root = Workspace:FindFirstChild(MONSTER_SPAWN_AUTHORING_ROOT)
        if root and not root:IsA("Folder") then
            error("Workspace." .. MONSTER_SPAWN_AUTHORING_ROOT .. " exists but is not a Folder")
        end
        if not root then
            root = Instance.new("Folder")
            root.Name = MONSTER_SPAWN_AUTHORING_ROOT
            root:SetAttribute("Game1Authoring", true)
            root.Parent = Workspace
        end
        local markerFolderName = if kind == "npc" then "NpcSpawns" else MONSTER_SPAWN_MARKER_FOLDER
        local folder = root:FindFirstChild(markerFolderName)
        if folder and not folder:IsA("Folder") then
            error(root:GetFullName() .. "." .. markerFolderName .. " exists but is not a Folder")
        end
        if not folder then
            folder = Instance.new("Folder")
            folder.Name = markerFolderName
            folder.Parent = root
        end
        return folder :: Folder
    end

    local function findMonsterSpawnMarker(spawnId: string, kind: string?): Model?
        local root = Workspace:FindFirstChild(MONSTER_SPAWN_AUTHORING_ROOT)
        local folder = root and root:FindFirstChild(if kind == "npc" then "NpcSpawns" else MONSTER_SPAWN_MARKER_FOLDER)
        if not folder then
            return nil
        end
        for _, child in ipairs(folder:GetChildren()) do
            if child:IsA("Model") and tostring(child:GetAttribute("SpawnId") or "") == spawnId then
                return child
            end
        end
        return nil
    end

    local function safeMonsterSpawnMarkerPart(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, transparency: number): Part
        local part = Instance.new("Part")
        part.Name = name
        part.Anchored = true
        part.CanCollide = false
        part.CanQuery = false
        part.CanTouch = false
        part.CastShadow = false
        part.Material = Enum.Material.Neon
        part.Color = color
        part.Size = size
        part.CFrame = cframe
        part.Transparency = transparency
        part.Parent = parent
        return part
    end

    local function monsterSpawnMarkerCFrame(position: any, yawDegrees: any): CFrame
        if typeof(position) ~= "table" then
            error("Monster Spawn position is missing")
        end
        local x = tonumber(position.x)
        local y = tonumber(position.y)
        local z = tonumber(position.z)
        if x == nil or y == nil or z == nil then
            error("Monster Spawn position is invalid")
        end
        return CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(tonumber(yawDegrees) or 0), 0)
    end

    local function monsterSpawnMarkerName(data: any): string
        local name = tostring(data.monsterName or data.monsterSlug or "Monster")
            :gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
        if name == "" then
            name = "Monster"
        end
        local shortId = tostring(data.spawnId or "spawn"):gsub("^spawn%-", ""):sub(1, 8)
        return string.format("%s_%s", name, shortId)
    end

    -- Editor-only rings: no physical geometry, no raycast interference and no
    -- BasePart size limit. Point's local X is world-up; adornment axis is Z.
    local function setZoneRing(point, name, radius, color, width, offset, zIndex)
        local ring = point:FindFirstChild(name)
        if radius <= 0 then
            if ring then ring:Destroy() end
            return
        end
        if not ring then
            ring = Instance.new("CylinderHandleAdornment")
            ring.Name = name
            ring.Adornee = point
            ring.Height = 0.06
            ring.DoubleSided = true
            ring.AlwaysOnTop = true
            ring.ZIndex = zIndex
            ring.Color3 = color
            ring.Transparency = 0.15
            ring.CFrame = CFrame.new(offset, 0, 0) * CFrame.Angles(0, math.pi / 2, 0)
        end
        -- Reset inner radius first when shrinking a ring.
        ring.InnerRadius = 0
        ring.Radius = radius
        ring.InnerRadius = math.max(0, radius - width)
        ring.Parent = point
    end

    local function updateMonsterZone(marker, data)
        local point = marker.PrimaryPart
        local radius = math.max(0, tonumber(data.spawnRadius) or 0)
        local home = if data.deathChase then 0 else math.max(0, tonumber(data.homeRadiusStuds) or 150)
        marker:SetAttribute("MapKey", tostring(data.mapKey or "main"))
        marker:SetAttribute("SpawnRadius", radius)
        marker:SetAttribute("MaxAlive", tonumber(data.maxAlive) or 1)
        marker:SetAttribute("BalanceId", data.balanceId)
        marker:SetAttribute("Level", data.level)
        marker:SetAttribute("Aggressive", data.aggressive)
        marker:SetAttribute("DeathChase", data.deathChase)
        marker:SetAttribute("PursuitMode", if data.deathChase then "DeathChase" else "HomeLeash")
        marker:SetAttribute("HomeRadiusStuds", if data.deathChase then nil else home)
        marker:SetAttribute("RespawnSeconds", data.respawnSeconds)
        marker:SetAttribute("Enabled", data.enabled ~= false)
        setZoneRing(point, "SpawnRadiusRing", radius, Color3.fromRGB(66, 214, 177), math.clamp(radius * 0.025, 0.2, 4), 0.18, 2)
        setZoneRing(point, "HomeLeashRing", home, Color3.fromRGB(255, 180, 65), math.clamp(home * 0.035, 0.45, 8), 0.10, 1)
        local text = marker.Label:FindFirstChildWhichIsA("TextLabel")
        local pursuit = if data.deathChase then "Death Chase" else string.format("Leash %g", home)
        text.Text = string.format("%s%s\n%d alive · Spawn %g · %s%s", tostring(data.monsterName or data.monsterSlug or "Monster"), if data.level then " · Lv." .. tostring(data.level) else "", tonumber(data.maxAlive) or 1, radius, pursuit, if marker:GetAttribute("SpawnState") == "preview" then " · PREVIEW" else "")
    end

    local function createMonsterSpawnMarker(data: any, markerState: string, actorKind: string?): Model
        local spawnId = tostring(data.spawnId or "")
        if not spawnId:match("^spawn%-%w[%w%-]+$") then
            error("Monster Spawn command has invalid spawnId")
        end
        local preview = markerState == "preview"
        local kind = if actorKind == "npc" then "npc" else "monster"
        local folder = monsterSpawnMarkerFolder(kind)
        for _, child in ipairs(folder:GetChildren()) do
            if child:IsA("Model") then
                local registeredCopy = not preview and tostring(child:GetAttribute("SpawnId") or "") == spawnId
                local previewCopy = tostring(child:GetAttribute("PreviewForSpawnId") or "") == spawnId
                if registeredCopy or previewCopy then
                    child:Destroy()
                end
            end
        end

        local world = monsterSpawnMarkerCFrame(data.position, data.yawDegrees)
        local color = preview and Color3.fromRGB(255, 111, 97) or Color3.fromRGB(66, 214, 177)
        local marker = Instance.new("Model")
        marker.Name = monsterSpawnMarkerName(data)
        marker:SetAttribute(if kind == "npc" then "Game1NpcSpawnMarker" else "Game1MonsterSpawnMarker", true)
        marker:SetAttribute("EntityKind", kind)
        marker:SetAttribute("SpawnState", markerState)
        marker:SetAttribute("SpawnId", preview and "" or spawnId)
        if preview then
            marker:SetAttribute("PreviewForSpawnId", spawnId)
        end
        marker:SetAttribute(if kind == "npc" then "NpcSlug" else "MonsterSlug", tostring(data.monsterSlug or ""))
        marker:SetAttribute(if kind == "npc" then "NpcName" else "MonsterName", tostring(data.monsterName or ""))
        marker:SetAttribute("MapKey", tostring(data.mapKey or "main"))
        marker:SetAttribute("PlaceId", tonumber(data.placeId) or game.PlaceId)
        marker:SetAttribute("YawDegrees", tonumber(data.yawDegrees) or 0)
        marker:SetAttribute("Enabled", data.enabled ~= false)
        marker.Parent = folder

        local point = safeMonsterSpawnMarkerPart(marker, "Point", Vector3.new(0.12, 2.2, 2.2), world * CFrame.Angles(0, 0, math.rad(90)), color, 0.18)
        point.Shape = Enum.PartType.Cylinder
        safeMonsterSpawnMarkerPart(marker, "Direction", Vector3.new(0.22, 0.12, 3.2), world * CFrame.new(0, 0.18, -1.6), color, 0.12)
        local billboard = Instance.new("BillboardGui")
        billboard.Name = "Label"
        billboard.Adornee = point
        billboard.AlwaysOnTop = true
        billboard.LightInfluence = 0
        billboard.Size = UDim2.fromOffset(250, 52)
        billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
        billboard.Parent = marker
        local text = Instance.new("TextLabel")
        text.BackgroundColor3 = Color3.fromRGB(17, 24, 33)
        text.BackgroundTransparency = 0.08
        text.BorderSizePixel = 0
        text.Size = UDim2.fromScale(1, 1)
        text.Font = Enum.Font.GothamSemibold
        text.TextColor3 = Color3.fromRGB(246, 248, 251)
        text.TextSize = 14
        text.TextWrapped = true
        if kind == "npc" then
            text.Text = string.format("%s\n%s%s", tostring(data.monsterName or data.monsterSlug or "NPC"), tostring(data.spawnId or ""), preview and " · PREVIEW" or "")
        end
        text.Parent = billboard
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 7)
        corner.Parent = text

        marker.PrimaryPart = point
        if kind == "monster" then
            local ok, err = pcall(updateMonsterZone, marker, data)
            if not ok then marker:Destroy(); error(err) end
            if preview then monsterDraftMarker = marker end
        end
        if preview and kind == "npc" then
            -- Only the unregistered, short-lived draft holds a rendered NPC.
            -- Registered markers remain lightweight regardless of population size.
            local attached, attachError = pcall(function()
                NpcSpawnPreview.Attach(ServerStorage, marker, tostring(data.monsterSlug or ""))
                NpcSpawnPreview.Move(marker, world.Position, tonumber(data.yawDegrees) or 0)
            end)
            if not attached then
                marker:Destroy()
                error(attachError)
            end
        end
        if not preview or kind == "npc" then Selection:Set({ marker }) end
        return marker
    end

    local function moveMonsterSpawnMarker(marker: Model, position: Vector3, yawDegrees: number)
        local world = monsterSpawnMarkerCFrame({ x = position.X, y = position.Y, z = position.Z }, yawDegrees)
        marker:SetAttribute("YawDegrees", yawDegrees)
        NpcSpawnPreview.Move(marker, position, yawDegrees)
        local point = marker:FindFirstChild("Point")
        if point and point:IsA("BasePart") then
            point.CFrame = world * CFrame.Angles(0, 0, math.rad(90))
        end
        local direction = marker:FindFirstChild("Direction")
        if direction and direction:IsA("BasePart") then
            direction.CFrame = world * CFrame.new(0, 0.18, -1.6)
        end
    end

    local function monsterSpawnCameraYaw(): number
        local camera = Workspace.CurrentCamera
        local look = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
        return math.deg(math.atan2(-look.X, -look.Z)) % 360
    end

    local function monsterSpawnPlacementResult(data: any, shouldCancel: (() -> boolean)?): any
        local expectedPlaceId = tonumber(data.placeId) or 0
        if expectedPlaceId > 0 and game.PlaceId > 0 and expectedPlaceId ~= game.PlaceId then
            error(string.format("Open PlaceId %d does not match Spawn PlaceId %d", game.PlaceId, expectedPlaceId))
        end

        if tostring(data.entityKind or "monster") == "npc" then
            return NpcSpawnPlacement.Place({
                plugin = plugin,
                Workspace = Workspace,
                UserInputService = UserInputService,
                data = data,
                cameraYaw = monsterSpawnCameraYaw,
                createMarker = createMonsterSpawnMarker,
                moveMarker = moveMonsterSpawnMarker,
            })
        end

        error("Monster zones are placed through Studio Monster Spawns")
    end

    -- Placement owns only the viewport gesture, not the form or Database save.
    -- Draft position is committed by the caller only after a world click.
    local function beginMonsterPlacement(data, onFinish)
        local mouse = plugin:GetMouse()
        local position = data.position
        local chosen = if position then Vector3.new(position.x, position.y, position.z)
            elseif mouse.Target then mouse.Hit.Position else Vector3.zero
        local yaw = data.yawDegrees or monsterSpawnCameraYaw()
        local initial = table.clone(data)
        initial.position = {x = chosen.X, y = chosen.Y, z = chosen.Z}
        initial.yawDegrees = yaw
        local preview = createMonsterSpawnMarker(initial, "preview", "monster")
        local connections = {}
        local closed = false
        local session = {}
        local function finish(result, reason, deactivated)
            if closed then return end
            closed = true
            for _, connection in ipairs(connections) do connection:Disconnect() end
            if not deactivated then plugin:Deactivate() end
            if not result then
                if monsterDraftMarker == preview then monsterDraftMarker = nil end
                preview:Destroy()
            end
            onFinish(result, reason)
        end
        function session.Cancel(reason)
            finish(nil, reason or "Placement cancelled")
        end
        function session.Update(current)
            if not closed and preview.Parent then updateMonsterZone(preview, current) end
        end
        local function move()
            if not mouse.Target or not preview.Parent then return false end
            chosen = mouse.Hit.Position
            yaw = monsterSpawnCameraYaw()
            moveMonsterSpawnMarker(preview, chosen, yaw)
            return true
        end
        local ok, err = pcall(function()
            plugin:Activate(true)
            table.insert(connections, mouse.Move:Connect(move))
            table.insert(connections, mouse.Button1Down:Connect(function()
                if move() then
                    finish({position = {x = chosen.X, y = chosen.Y, z = chosen.Z}, yawDegrees = yaw})
                end
            end))
            table.insert(connections, UserInputService.InputBegan:Connect(function(input)
                -- Studio may already have consumed Escape; cancellation still wins.
                if input.KeyCode == Enum.KeyCode.Escape then session.Cancel() end
            end))
            table.insert(connections, plugin.Deactivation:Connect(function()
                finish(nil, "Placement cancelled", true)
            end))
            table.insert(connections, services.RunService:GetPropertyChangedSignal("RunState"):Connect(function()
                if services.RunService:IsRunning() then session.Cancel("Stop Play before editing spawn zones") end
            end))
        end)
        if not ok then
            for _, connection in ipairs(connections) do connection:Disconnect() end
            preview:Destroy()
            plugin:Deactivate()
            error(err)
        end
        return session
    end

    local function handleMonsterSpawn(data: any)
        local kind = tostring(data.entityKind or "monster")
        local result = {
            command = "monster-spawn",
            project = "game1",
            schemaVersion = 1,
            action = tostring(data.action or ""),
            operationId = tostring(data.operationId or ""),
            spawnId = tostring(data.spawnId or ""),
            placeId = game.PlaceId,
            universeId = game.GameId,
            placeName = game.Name,
            mapKey = tostring(data.mapKey or "main"),
        }
        local staged = nil
        local ok, operationError = xpcall(function()
            local isDatabaseCommand = kind == "monster" and (data.action == "database-delete" or data.action == "select")
            if tostring(data.project or "") ~= "game1" or tonumber(data.schemaVersion) ~= 1 or (kind ~= "npc" and not isDatabaseCommand) then
                error("invalid game1 actor spawn command")
            end
            local action = tostring(data.action or "")
            if action == "database-delete" then
                assert(kind == "monster" and not services.RunService:IsRunning(), "Stop Play before deleting zones")
                assert(tonumber(data.placeId) == game.PlaceId, "Open the zone's Place before deleting")
                local root = Workspace:FindFirstChild(MONSTER_SPAWN_AUTHORING_ROOT)
                local folder = root and root:FindFirstChild(MONSTER_SPAWN_MARKER_FOLDER)
                staged = SpawnDeletion.stage(folder, data)
                result.entityKind = kind
                result.markerCount = staged.markerCount
                result.staged = true
            elseif action == "place" then
                local placed = monsterSpawnPlacementResult(data)
                for key, value in pairs(placed) do
                    result[key] = value
                end
            elseif action == "upsert" then
                local expectedPlaceId = tonumber(data.placeId) or 0
                if expectedPlaceId > 0 and game.PlaceId > 0 and expectedPlaceId ~= game.PlaceId then
                    error(string.format("Open PlaceId %d does not match Spawn PlaceId %d", game.PlaceId, expectedPlaceId))
                end
                local marker = createMonsterSpawnMarker(data, "registered", kind)
                result.markerPath = marker:GetFullName()
                result.synchronized = true
            elseif action == "select" then
                local marker
                if kind == "monster" then
                    assert(not services.RunService:IsRunning(), "Stop Play before showing zones")
                    assert(tonumber(data.placeId) == game.PlaceId, "Open the zone's Place before showing")
                    local root = Workspace:FindFirstChild(MONSTER_SPAWN_AUTHORING_ROOT)
                    local folder = root and root:FindFirstChild(MONSTER_SPAWN_MARKER_FOLDER)
                    marker = SpawnSelection.find(folder, data)
                else
                    marker = findMonsterSpawnMarker(tostring(data.spawnId or ""), kind)
                    assert(marker, "Registered NPC Spawn marker was not found in Studio")
                end
                SpawnSelection.focus(marker, Selection, Workspace.CurrentCamera, kind == "monster")
                result.entityKind = kind
                result.selected = true
                result.markerPath = marker:GetFullName()
                result.synchronized = true
            elseif action == "delete" then
                local spawnId = tostring(data.spawnId or "")
                local marker = findMonsterSpawnMarker(spawnId, kind)
                if marker then
                    marker:Destroy()
                end
                for _, child in ipairs(monsterSpawnMarkerFolder(kind):GetChildren()) do
                    if child:IsA("Model") and tostring(child:GetAttribute("PreviewForSpawnId") or "") == spawnId then
                        child:Destroy()
                    end
                end
                result.deleted = marker ~= nil
                result.synchronized = true
            elseif action == "sync" then
                local folder = monsterSpawnMarkerFolder(kind)
                for _, child in ipairs(folder:GetChildren()) do
                    if child:IsA("Model") and child:GetAttribute(if kind == "npc" then "Game1NpcSpawnMarker" else "Game1MonsterSpawnMarker") == true then
                        child:Destroy()
                    end
                end
                local created = 0
                local skipped = 0
                local syncedSpawnIds = {}
                for _, record in ipairs(typeof(data.records) == "table" and data.records or {}) do
                    local recordPlaceId = tonumber(record.placeId) or 0
                    if recordPlaceId == 0 or game.PlaceId == 0 or recordPlaceId == game.PlaceId then
                        createMonsterSpawnMarker(record, "registered", kind)
                        created += 1
                        table.insert(syncedSpawnIds, tostring(record.spawnId or ""))
                    else
                        skipped += 1
                    end
                end
                result.synchronized = true
                result.created = created
                result.skipped = skipped
                result.syncedSpawnIds = syncedSpawnIds
            else
                error("unsupported Monster Spawn action: " .. action)
            end
        end, debug.traceback)

        if not ok then
            result.error = tostring(operationError)
            warn("[game1 plugin] Monster Spawn command failed: " .. tostring(operationError))
        end
        local postOk, postError = pcall(postMonsterSpawnResult, result)
        if staged then
            -- The host sends success only after both source files commit.
            -- If the response was lost, reconcile with the authoritative manifest.
            local committed = ok and postOk
            if ok and not postOk then
                local reconciled = deletionCommitted(result.spawnId)
                committed = reconciled == true
                if reconciled == nil then
                    warn("[game1] Zone deletion not confirmed; Refresh Database / restore markers before Play")
                end
            end
            SpawnDeletion.finish(staged, committed)
            if committed and services.onDatabaseDeleted then services.onDatabaseDeleted(result.spawnId) end
        end
        if not postOk then
            warn("[game1 plugin] failed to report Monster Spawn result: " .. tostring(postError))
        end
    end


    return handleMonsterSpawn, {
        Place = beginMonsterPlacement,
        UpdatePreview = function(data)
            local marker = monsterDraftMarker
            if marker and marker.Parent and marker:GetAttribute("PreviewForSpawnId") == data.spawnId then
                updateMonsterZone(marker, data)
            elseif data.position then
                createMonsterSpawnMarker(data, "preview", "monster")
            end
        end,
        Draw = function(data, preview) return createMonsterSpawnMarker(data, if preview then "preview" else "registered", "monster") end,
        ClearPreview = function(id)
            if monsterDraftMarker and monsterDraftMarker:GetAttribute("PreviewForSpawnId") == id then
                monsterDraftMarker = nil
            end
            for _, child in ipairs(monsterSpawnMarkerFolder("monster"):GetChildren()) do
                if child:IsA("Model") and child:GetAttribute("PreviewForSpawnId") == id then child:Destroy() end
            end
        end,
        Delete = function(id)
            local marker = findMonsterSpawnMarker(id, "monster")
            if marker then marker:Destroy() end
        end,
        Restore = function(records)
            local folder = monsterSpawnMarkerFolder("monster")
            for _, child in ipairs(folder:GetChildren()) do
                if child:IsA("Model") and child:GetAttribute("Game1MonsterSpawnMarker") == true then child:Destroy() end
            end
            for _, record in ipairs(records) do createMonsterSpawnMarker(record, "registered", "monster") end
        end,
    }
end
