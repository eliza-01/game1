--!strict
-- Indexed once from actual placements. A stage can guide to its known authored
-- enemy/NPC spawn, never an approximate model name or an unplaced item source.
local Npcs = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Placement = require(script.Parent:WaitForChild("NpcPlacedRole"))
local Monsters = require(script.Parent.Parent:WaitForChild("monster"):WaitForChild("MonsterSpawnRegistry"))
type Spot = {point: Vector3, spawnId: string}
local locations: {[string]: {[string]: {Spot}}} = {npc={},kill={}}

local function spot(record: any): Spot?
    local p, id = record.position, record.spawnId
    if type(id) ~= "string" or id == "" or type(p) ~= "table" then return nil end
    for _, key in ipairs({"x","y","z"}) do
        local n = p[key]
        if type(n) ~= "number" or n ~= n or math.abs(n) == math.huge then return nil end
    end
    return {point=Vector3.new(p.x,p.y,p.z),spawnId=id}
end
local function remember(kind: string, key: any, record: any)
    if type(key) ~= "string" or key == "" or not Placement.IsActive(record) then return end
    local entry = spot(record)
    if not entry then return end
    local candidates = locations[kind][key] or {}
    table.insert(candidates,entry)
    locations[kind][key] = candidates
end
for _, rec in ipairs(Npcs.records or {}) do
    local definition = (Npcs.definitions or {})[rec.npcDefinitionId]
    if definition and definition.assetSlug == rec.monsterSlug then remember("npc",rec.npcDefinitionId,rec) end
end
for _, rec in ipairs(Monsters.records or {}) do
    if not rec.testOwner then remember("kill",rec.balanceId or rec.monsterSlug,rec) end
end

local Destination = {}
function Destination.Resolve(kind: string?, key: string?, origin: Vector3?): Vector3?
    local group = kind and locations[kind]
    local spots = group and key and group[key]
    if not spots then return nil end
    local authored: {[string]: Spot} = {}
    local function squared(point: Vector3): number
        if not origin then return 0 end
        local offset = point - origin
        return offset:Dot(offset)
    end
    local fallback: Spot? = nil
    local fallbackDistance = math.huge
    for _, value in ipairs(spots) do
        authored[value.spawnId] = value
        local distance = squared(value.point)
        if distance < fallbackDistance then
            fallback, fallbackDistance = value, distance
        end
    end
    -- Prefer a currently available member of the relevant authored population,
    -- but point to that stable spawn while it roams or respawns.
    local folder = workspace:FindFirstChild(if kind == "npc" then "NPCs" else "Monsters")
    local best: Spot? = nil
    local bestDistance = math.huge
    for _, model in if folder then folder:GetChildren() else {} do
        if not model:IsA("Model") or model:GetAttribute("LifeState") ~= "Alive" or not model.PrimaryPart then continue end
        local spawnId = model:GetAttribute("SpawnId")
        local value = if type(spawnId) == "string" then authored[spawnId] else nil
        local matches = if kind == "npc" then model:GetAttribute("Game1NpcRuntime") == true
            and model:GetAttribute("NpcDefinitionId") == key
            else model:GetAttribute("Game1MonsterRuntime") == true and model:GetAttribute("MonsterQuestTargetId") == key
                and model:GetAttribute("Game1GameplayTestOwner") == nil
        if value and matches then
            local distance = squared(model.PrimaryPart.Position)
            if distance < bestDistance then best, bestDistance = value, distance end
        end
    end
    local found = best or fallback
    return if found then found.point else nil
end
return table.freeze(Destination)
