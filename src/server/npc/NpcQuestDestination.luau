--!strict
local Spawns = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Destination = {}

function Destination.Resolve(quest: any, origin: Vector3): Vector3?
    if #quest.destination == 3 then return Vector3.new(table.unpack(quest.destination)) end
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

return table.freeze(Destination)
