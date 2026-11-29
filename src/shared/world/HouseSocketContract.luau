--!strict
-- Shared definitions only. Authoring, presentation, and runtime handlers must
-- not infer mechanics from string fragments outside this contract.
local Contract = {}

export type SocketDefinition = {
    name: string,
    role: string,
    action: string,
    interact: boolean,
    placeholder: string?,
    optional: boolean?,
}

local definitions: {SocketDefinition} = {
    {name = "door_01_handle_outside_socket", role = "door", action = "Открыть дверь", interact = false},
    {name = "door_01_handle_inside_socket", role = "door", action = "Открыть дверь", interact = true},
    {name = "door_01_padlock_01_outside_socket", role = "padlock_mount", action = "Опора замка", interact = false, optional = true},
    {name = "door_01_padlock_01_inside_socket", role = "padlock_mount", action = "Опора замка", interact = false, optional = true},
    {name = "chest_01_socket", role = "chest", action = "Открыть сундук", interact = true, placeholder = "chest"},
    {name = "elevator_01_socket", role = "elevator", action = "Подняться на 2 этаж", interact = true},
    {name = "elevator_02_socket", role = "elevator", action = "Спуститься на 1 этаж", interact = true, optional = true},
    {name = "elevator_03_socket", role = "elevator", action = "Спуститься на 2 этаж", interact = true, optional = true},
    {name = "chimney_01_socket", role = "chimney", action = "Дымоход", interact = false},
    {name = "fireplace_01_socket", role = "fireplace", action = "Разжечь огонь", interact = true, optional = true},
    {name = "house_floor_03_spawn_socket", role = "spawn", action = "Этаж 3", interact = false, optional = true},
    {name = "house_floor_01_spawn_socket", role = "spawn", action = "Этаж 1", interact = false},
    {name = "house_floor_02_spawn_socket", role = "spawn", action = "Этаж 2", interact = false},
}
for i=1,15 do
    -- Match house_level5_01_remesh.blend: 01..09, then 010..015.
    local houseplantName = if i < 10
        then string.format("houseplant_%02d", i)
        else string.format("houseplant_%03d", i)
    table.insert(definitions, {name=houseplantName,role="houseplant",
        action="Растение",interact=false,optional=true})
end
local byName: {[string]: SocketDefinition} = {}
for _, definition in definitions do
    byName[definition.name] = table.freeze(definition)
end

Contract.Definitions = table.freeze(definitions)
Contract.PadlockSockets = table.freeze({
    "door_01_padlock_01_outside_socket",
    "door_01_padlock_01_inside_socket",
})
function Contract.HasPadlock(sockets: {[string]: any}): boolean
    for _, name in Contract.PadlockSockets do
        if sockets[name] then return true end
    end
    return false
end
function Contract.Get(name: string): SocketDefinition?
    return byName[name]
end

return table.freeze(Contract)
