--!strict
local Surface = {}
local CELL = 1.5
local LAYER = 4
local WINDOW = 0.1
local MAX_PROBES = 8
type Patch = {position: Vector3, normal: Vector3, sampledAt: number, found: boolean}

function Surface.Create()
    local cache: {[string]: Patch} = {}
    local params = RaycastParams.new()
    params.RespectCanCollide = true
    params.FilterType = Enum.RaycastFilterType.Exclude
    local sampledCharacter: Model? = nil
    local windowStart, probes = 0, 0
    local nextSweep = 0
    return function(point: Vector3, character: Model, now: number): (Vector3?, Vector3?)
        if sampledCharacter ~= character then
            sampledCharacter = character
            local excluded: {Instance} = {character}
            for _, name in {"NPCs", "Monsters"} do
                local folder = workspace:FindFirstChild(name)
                if folder then table.insert(excluded, folder) end
            end
            params.FilterDescendantsInstances = excluded
            table.clear(cache)
        end
        if now >= windowStart + WINDOW then windowStart, probes = now, 0 end
        if now >= nextSweep then
            nextSweep = now + 2
            for key, patch in cache do
                if now - patch.sampledAt > 2 then cache[key] = nil end
            end
        end
        local x, y, z = math.floor(point.X / CELL), math.floor(point.Y / LAYER), math.floor(point.Z / CELL)
        local key = string.format("%d/%d/%d", x, y, z)
        local patch = cache[key]
        if (not patch or now - patch.sampledAt > 0.6) and probes < MAX_PROBES then
            probes += 1
            local hit = workspace:Raycast(point + Vector3.yAxis * 1.6, -Vector3.yAxis * 8, params)
            patch = {position = if hit then hit.Position else point,
                normal = if hit then hit.Normal else Vector3.yAxis,
                sampledAt = now, found = hit ~= nil and hit.Normal.Y > 0.4}
            cache[key] = patch
        end
        if not patch or not patch.found then return nil, nil end
        -- Reuse the sampled plane while keeping the route's exact horizontal centerline.
        local normal = patch.normal
        local delta = point - patch.position
        local height = patch.position.Y - (delta.X * normal.X + delta.Z * normal.Z) / normal.Y
        return Vector3.new(point.X, height, point.Z), normal
    end
end

return table.freeze(Surface)
