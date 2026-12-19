-- Quest domain: destination and route resolution only. No prompts or UI.
--!strict
local Spawns = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Mode = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("world"):WaitForChild("QuestRouteMode"))
local Service = {}

local function pointAt(raw: any): Vector3?
    if type(raw) ~= "table" or #raw ~= 3 then return nil end
    for i = 1, 3 do
        local n = raw[i]
        if type(n) ~= "number" or n ~= n or math.abs(n) == math.huge then return nil end
    end
    return Vector3.new(raw[1],raw[2],raw[3])
end

function Service.ResolveDestination(quest: any, origin: Vector3): Vector3?
    local authored = pointAt(quest.destination)
    if authored then return authored end
    if type(quest.targetNpcId) ~= "string" or quest.targetNpcId == "" then return nil end
    local folder = workspace:FindFirstChild("NPCs")
    local best, range = nil, math.huge
    for _, npc in if folder then folder:GetChildren() else {} do
        if npc:IsA("Model") and npc:GetAttribute("NpcDefinitionId") == quest.targetNpcId
            and npc:GetAttribute("LifeState") == "Alive" and npc.PrimaryPart then
            local point = npc.PrimaryPart.Position
            local distance = (point - origin).Magnitude
            if distance < range then best, range = point, distance end
        end
    end
    if best then return best end
    for _, record in Spawns.records do
        if record.enabled and record.npcDefinitionId == quest.targetNpcId
            and (record.placeId == 0 or record.placeId == game.PlaceId) then
            local point = Vector3.new(record.position.x, record.position.y, record.position.z)
            local distance = (point - origin).Magnitude
            if distance < range then best, range = point, distance end
        end
    end
    return best
end

function Service.Route(quest: any, origin: Vector3): ({Vector3}?, Vector3?)
    if not Mode.LegacyTrailEnabled then
        local target = Service.ResolveDestination(quest,origin)
        if target then return nil,target end
        local points = if type(quest.route) == "table" then quest.route.path else nil
        local last = if type(points) == "table" then points[#points] else nil
        return nil, pointAt(last)
    end
    local path = {}
    for _, point in ipairs(quest.route and quest.route.path or {}) do
        table.insert(path, Vector3.new(table.unpack(point)))
    end
    return path, if #path >= 2 then path[#path] else Service.ResolveDestination(quest, origin)
end

return table.freeze(Service)
