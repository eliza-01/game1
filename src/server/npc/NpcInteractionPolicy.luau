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
    local hasQuest = type(payload.questId) == "string" and payload.questId ~= ""
    -- Service dialogs must opt in explicitly. A narrative line must never be
    -- skipped merely because it currently has one action.
    if not hasQuest and payload.dialogKind == "service" and #actions == 1 then
        return {mode = "direct", options = actions}
    end
    if #actions > 0 then
        return {mode = "choice", options = actions}
    end
    return {mode = "dialog", options = {}}
end

return table.freeze(Policy)
