-- Pure server-side projection. Persistence and event authorization belong to callers.
local ItemObjective = require(script.Parent:WaitForChild("QuestItemObjective"))
local Evaluator = {}

local function natural(value)
    return type(value) == "number" and value == value and value >= 1
        and value < 2 ^ 31 and value % 1 == 0
end

local function validId(value)
    return type(value) == "string" and #value > 0 and #value <= 64
        and value:match("^[a-z0-9][a-z0-9_]*$") ~= nil
end

function Evaluator.Evaluate(definition, progress, inventory)
    if type(definition) ~= "table" or type(definition.objectives) ~= "table"
        or #definition.objectives == 0 or #definition.objectives > 100 then
        return nil, "invalid_definition"
    end
    if type(progress) ~= "table" or (progress.status ~= "active" and progress.status ~= "completed")
        or type(progress.counts) ~= "table" then return nil, "invalid_progress" end
    local entries = 0
    for key in pairs(definition.objectives) do
        if not natural(key) or key > #definition.objectives then return nil, "invalid_definition" end
        entries += 1
    end
    if entries ~= #definition.objectives then return nil, "invalid_definition" end
    local finalized = progress.status == "completed"
    local results, seen, firstIncomplete = {}, {}, nil
    for index, objective in ipairs(definition.objectives) do
        if type(objective) ~= "table" or not validId(objective.id) or seen[objective.id]
            or not natural(objective.count) then return nil, "invalid_objective" end
        seen[objective.id] = true
        local complete, current
        if objective.type == "possess" then
            local result, reason = ItemObjective.Evaluate(objective.itemId, objective.count, inventory, finalized)
            if not result then return nil, reason end
            complete, current = result.complete, result.current
        elseif objective.type == "talk" or objective.type == "kill" then
            if not validId(objective.targetId) then return nil, "invalid_objective" end
            local value = progress.counts[objective.id]
            if value == nil then value = 0 end
            if type(value) ~= "number" or value ~= value or value < 0 or value % 1 ~= 0 or value > objective.count then
                return nil, "invalid_progress"
            end
            current, complete = value, finalized or value >= objective.count
        else
            return nil, "unsupported_objective"
        end
        if not complete and not firstIncomplete then firstIncomplete = index end
        results[index] = {id = objective.id, complete = complete, current = current, required = objective.count}
    end
    return {status = if finalized then "completed" elseif firstIncomplete then "active" else "ready",
        currentObjective = firstIncomplete, objectives = results}
end

return table.freeze(Evaluator)
