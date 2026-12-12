-- Shared node progress and incremental, exact integer loot budget.
-- No Roblox Instances, clocks, or network in this domain model.
local State = {}
function State.Create(required, reward)
    local progress = 0
    local api = {}
    function api.Hit(owner, power, active, grant)
        if progress >= required or type(power) ~= "number" or power < 1
            or power == math.huge or power ~= math.floor(power) or not active(owner) then return false end
        local nextProgress = math.min(progress + power, required)
        -- Cumulative integer allocation avoids both rounding loss and extra loot
        -- from high power, overkill, or alternating players. No contribution map.
        local amount = math.floor(nextProgress * reward / required)
            - math.floor(progress * reward / required)
        if amount > 0 and not grant({[owner] = amount}) then return false end
        progress = nextProgress
        return true, progress == required, progress
    end
    function api.Reset()
        progress = 0
    end
    return table.freeze(api)
end
return table.freeze(State)
