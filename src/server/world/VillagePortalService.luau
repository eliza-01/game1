-- Server-owned walk-through village portals. No client remote or physics touch
-- events: the custom Character RootCollider deliberately has CanTouch=false.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Root = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Character = script.Parent.Parent:WaitForChild("character")
local Clearance = require(Character:WaitForChild("CharacterDestinationClearance"))
local Transfer = require(Character:WaitForChild("CharacterWorldTransfer"))
local Policy = require(script.Parent:WaitForChild("VillagePortalPolicy"))
local Service = {}
local TAG = "Game1VillagePortal"
local started = false

local function entries()
    local routes = {}
    local duplicates = {}
    for _, model in CollectionService:GetTagged(TAG) do
        if not model:IsA("Model") or not model:IsDescendantOf(workspace) then continue end
        local id = model:GetAttribute("PortalRouteId")
        local target = model:GetAttribute("PortalTargetId")
        local wood = model:FindFirstChild("wood")
        local entry = wood and wood:FindFirstChild("VillagePortalEntry")
        local arrival = wood and wood:FindFirstChild("VillagePortalArrival")
        if type(id) ~= "string" or type(target) ~= "string" or id == target
            or not entry or not entry:IsA("Attachment")
            or not arrival or not arrival:IsA("Attachment") then continue end
        if routes[id] then duplicates[id] = true end
        routes[id] = {model = model, id = id, target = target, entry = entry, arrival = arrival}
    end
    for id in pairs(duplicates) do routes[id] = nil end
    local paired = {}
    for id, route in pairs(routes) do
        local target = routes[route.target]
        if target and target.target == id then paired[id] = route end
    end
    return paired
end

function Service.Start()
    if started then return end
    started = true
    local routes = entries()
    local blockedUntil = {}
    local mustExit = {}
    local function refresh() routes = entries() end
    CollectionService:GetInstanceAddedSignal(TAG):Connect(refresh)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(refresh)
    Players.PlayerRemoving:Connect(function(player)
        blockedUntil[player] = nil
        mustExit[player] = nil
    end)
    -- One inexpensive 10 Hz pass. No spatial queries except on actual entry.
    task.spawn(function()
        while true do
            if next(routes) then
                local now = os.clock()
                for _, player in Players:GetPlayers() do
                    local root = Root.Get(player)
                    local character = player.Character
                    if not root or not character then
                        mustExit[player] = nil
                        continue
                    end
                    local route
                    for _, candidate in pairs(routes) do
                        if candidate.entry:IsDescendantOf(workspace)
                            and Policy.Contains(candidate.entry.WorldCFrame:PointToObjectSpace(root.Position)) then
                            route = candidate
                            break
                        end
                    end
                    if not route then
                        mustExit[player] = nil
                        continue
                    end
                    if mustExit[player] or now < (blockedUntil[player] or 0)
                        or root.Anchored or character:GetAttribute("SkillStunned") == true
                        or character:GetAttribute("SkillCastMovementSerial") ~= nil then continue end
                    local target = routes[route.target]
                    if not target or not target.arrival:IsDescendantOf(workspace) then continue end
                    -- Reuse the same grounded clearance and transfer path as home/skills;
                    -- the destination marker travels with its gate when a biome is moved.
                    local frame = Clearance.ResolveLand(character, target.arrival.WorldCFrame)
                    if frame then
                        mustExit[player] = true
                        blockedUntil[player] = now + Policy.CooldownSeconds
                        Transfer.Apply(player, character, root, frame, "portal")
                    else
                        -- Avoid expensive repeat clearance checks if arrival is obstructed.
                        blockedUntil[player] = now + Policy.CooldownSeconds
                    end
                end
            end
            task.wait(Policy.SampleSeconds)
        end
    end)
end

return table.freeze(Service)
