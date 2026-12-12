-- Shared node progress, proportional largest-remainder loot, atomic commit.
-- No Roblox Instances, clocks, or network in this domain model.
local State = {}
function State.Create(required, reward)
    local progress, contributions, depleted = 0, {}, false
    local api = {}
    function api.Hit(owner, power, active, grant)
        if depleted or type(power) ~= "number" or power < 1 or power ~= math.floor(power) then return false end
        local delta = math.min(power, required - progress)
        local nextProgress = progress + delta
        local nextContributions = table.clone(contributions)
        nextContributions[owner] = (nextContributions[owner] or 0) + delta
        if nextProgress == required then
            local total, rows = 0, {}
            for contributor, count in pairs(nextContributions) do
                if active(contributor) then
                    total = total + count
                    table.insert(rows, {owner=contributor, count=count})
                end
            end
            if total == 0 then return false end
            local awards, allocated = {}, 0
            for _, row in ipairs(rows) do
                local product = reward * row.count
                row.amount = math.floor(product / total)
                row.remainder = product % total
                allocated = allocated + row.amount
            end
            table.sort(rows, function(a,b)
                if a.remainder == b.remainder then return a.owner.UserId < b.owner.UserId end
                return a.remainder > b.remainder
            end)
            for i = 1, reward - allocated do rows[i].amount = rows[i].amount + 1 end
            for _, row in ipairs(rows) do
                if row.amount > 0 then awards[row.owner] = row.amount end
            end
            if not grant(awards) then return false end
            depleted = true
        end
        progress, contributions = nextProgress, nextContributions
        return true, depleted, progress
    end
    function api.Reset()
        progress, contributions, depleted = 0, {}, false
    end
    return table.freeze(api)
end
return table.freeze(State)
