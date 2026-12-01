-- Spatial wake for deferred idle AI only. The existing scheduler owns all
-- deadlines, decisions, damage and navigation. No extra frame subscription.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Grid = require(Shared:WaitForChild("world"):WaitForChild("SpatialEnvelopeGrid"))
local Wake = {}
Wake.__index = Wake
local INTERVAL = 0.1
local MARGIN = 4 -- early wake, not extra aggro range
local MAX_ENVELOPE = 512 -- oversized profiles retain normal cadence

function Wake.new(players, wake, playerReach)
    return setmetatable({grid = Grid.new(64), entries = {}, players = players, wake = wake, playerReach = playerReach, demandCount = 0, nextScan = 0}, Wake)
end

function Wake:Remove(agent)
    local record = self.entries[agent]
    if record and record.demandAllows then self.demandCount = self.demandCount - 1 end
    self.entries[agent] = nil
    self.grid:Remove(agent)
end

local function qualifies(record, player, distanceSquared)
    if record.aggro and distanceSquared <= record.aggro * record.aggro then return true end
    return record.demandAllows and record.demandAllows(player, MARGIN)
end

function Wake:Defer(agent, aggro, demandRadius, demandAllows, demandEnvelope, nearDelay, dormantDelay, base)
    self:Remove(agent)
    local radius = math.max(aggro or 0, demandRadius or 0) + MARGIN
    local root = agent.root
    -- Keep ordinary cadence for unstable/oversized envelopes. The dormant
    -- deadline is also a bounded safety refresh for externally moved actors.
    if not root or not root.Parent or radius ~= radius or radius > MAX_ENVELOPE then return base end
    if not root.Anchored and root.AssemblyLinearVelocity.Magnitude > 0.5 then return base end
    local position = root.Position
    local record = {radius=radius, aggro=aggro and aggro + MARGIN, demandAllows=demandAllows}
    if self.players.HasNearby(position, radius, function(player, distanceSquared)
        return qualifies(record, player, distanceSquared)
    end) then return demandRadius and base or nearDelay end
    self.entries[agent] = record
    if demandAllows then self.demandCount = self.demandCount + 1 end
    -- Index only the local FULL/aggro envelope; expand the player query by
    -- that player's real weapon reach, not maximum bow range on every actor.
    self.grid:Set(agent, position.X, position.Z, math.max(aggro or 0, demandEnvelope or 0) + MARGIN)
    return dormantDelay
end

function Wake:Observe(now)
    if self.grid.count == 0 or now < self.nextScan then return end
    self.nextScan = now + INTERVAL
    local ready = {}
    self.players.VisitPositions(function(x, z, player)
        local bucket
        if self.demandCount > 0 then
            bucket = self.grid:QueryRadius(x, z, self.playerReach(player))
        else bucket = self.grid:Query(x, z) end
        if not bucket then return end
        for agent in pairs(bucket) do
            local root = agent.root
            if not agent.active or not root or not root.Parent then
                ready[agent] = true
            else
                local p = root.Position
                local dx, dz = p.X - x, p.Z - z
                local record = self.entries[agent]
                local distanceSquared = dx * dx + dz * dz
                if distanceSquared <= record.radius * record.radius and qualifies(record, player, distanceSquared) then
                    ready[agent] = true
                end
            end
        end
    end)
    for agent in pairs(ready) do
        self:Remove(agent)
        self.wake(agent)
    end
end

return Wake
