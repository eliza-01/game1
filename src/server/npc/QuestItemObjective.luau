-- Pure evaluation of possession objectives against an authoritative inventory snapshot.
-- A completed quest is immutable; an active objective is always re-evaluated.
local Objective = {}

local function natural(value)
    return type(value) == "number" and value == value and value >= 1
        and value < 2 ^ 31 and value % 1 == 0
end

function Objective.Evaluate(itemId, required, rows, questCompleted)
    if not natural(itemId) or not natural(required) then return nil, "invalid_objective" end
    if questCompleted == true then return {complete = true, finalized = true} end
    if type(rows) ~= "table" then return nil, "inventory_unavailable" end
    local count = 0
    for key in pairs(rows) do
        if not natural(key) or key > #rows then return nil, "inventory_snapshot_invalid" end
        count += 1
    end
    if count ~= #rows then return nil, "inventory_snapshot_invalid" end
    local total = 0
    for _, row in ipairs(rows) do
        if type(row) ~= "table" or not natural(row.itemId) or not natural(row.quantity) then
            return nil, "inventory_snapshot_invalid"
        end
        if row.itemId == itemId then total += row.quantity end
    end
    return {complete = total >= required, current = total, required = required, finalized = false}
end

return table.freeze(Objective)
