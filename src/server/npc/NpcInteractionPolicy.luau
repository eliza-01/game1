-- Pure server policy for choosing direct service access or a dialogue choice.
--!strict
local Policy = {}

export type Result = {
    mode: string,
    options: {any},
}

local function actionsOf(payload: any): {any}
    local result = {}
    for _, action in ipairs(payload.actions or {}) do
        if type(action) == "table" and type(action.type) == "string" and action.type ~= "" then
            table.insert(result, action)
        end
    end
    return result
end

function Policy.Resolve(payload: any): Result
    local actions = actionsOf(payload)
    -- Only authored role services enter this policy. Quest options are handled separately.
    if #actions == 1 then
        return {mode = "direct", options = actions}
    end
    if #actions > 0 then
        return {mode = "choice", options = actions}
    end
    return {mode = "dialog", options = {}}
end

return table.freeze(Policy)
