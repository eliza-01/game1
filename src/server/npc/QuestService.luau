-- Quest domain: destination and route resolution only. No prompts or UI.
--!strict
local Spawns = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Service = {}

function Service.ResolveDestination(quest: any, origin: Vector3): Vector3?
    if type(quest.destination) == "table" and #quest.destination == 3 then
        return Vector3.new(table.unpack(quest.destination))
    end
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

function Service.Route(quest: any, origin: Vector3): ({Vector3}, Vector3?)
    local path = {}
    for _, point in ipairs(quest.route and quest.route.path or {}) do
        table.insert(path, Vector3.new(table.unpack(point)))
    end
    return path, if #path >= 2 then path[#path] else Service.ResolveDestination(quest, origin)
end

return table.freeze(Service)
