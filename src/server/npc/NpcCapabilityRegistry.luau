-- Server capability registry. Dialogs emit actions; domain services own handlers.
--!strict
local Registry = {}
local handlers: {[string]: (Player, Model, any) -> ()} = {}

function Registry.Register(actionType: string, handler: (Player, Model, any) -> ())
    assert(type(actionType) == "string" and actionType ~= "", "action type is required")
    assert(handlers[actionType] == nil, "duplicate NPC capability: " .. actionType)
    handlers[actionType] = handler
end

function Registry.Dispatch(player: Player, npc: Model, action: any)
    if type(action) ~= "table" or type(action.type) ~= "string" then return false end
    local handler = handlers[action.type]
    if not handler then
        warn("[game1][npc] no capability handler: " .. action.type)
        return false
    end
    handler(player, npc, action)
    return true
end

return Registry
