--!strict
-- Shared definitions only. Authoring, presentation, and runtime handlers must
-- not infer mechanics from string fragments outside this contract.
local Contract = {}

export type SocketDefinition = {
    name: string,
    role: string,
    action: string,
    interact: boolean,
    optional: boolean?,
}

local definitions: {SocketDefinition} = {
    {name = "door_01_hinge_socket", role = "door", action = "Открыть дверь", interact = true, optional = true},
    {name = "door_01_padlock_01_outside_socket", role = "padlock_mount", action = "Опора замка", interact = false, optional = true},
    {name = "door_01_padlock_01_inside_socket", role = "padlock_mount", action = "Опора замка", interact = false, optional = true},
    {name = "chest_01_socket", role = "chest", action = "Открыть сундук", interact = true},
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
    local houseplantName = string.format("houseplant_%02d_socket", i)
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
function Contract.IsShutter(name: string): boolean
    return name:match("^window_%d%d_shutter_0[12]_socket$") ~= nil and name:sub(8,9) ~= "00"
end
function Contract.Get(name: string): SocketDefinition?
    local definition = byName[name]
    if definition then return definition end
    if Contract.IsShutter(name) then
        definition = table.freeze({name=name,role="shutter",action="Открыть ставню",interact=true,optional=true})
        byName[name] = definition
        return definition
    end
    return nil
end
-- Discover only actual/registered shutter names; do not loop over 198 possible
-- markers in each of hundreds of houses. Static definitions remain unchanged.
function Contract.ForAnchors(anchors: {[string]: any}, authored: any): {SocketDefinition}
    local result = table.clone(definitions)
    local names = {}
    for name in anchors do
        if Contract.IsShutter(name) then names[name] = true end
    end
    if authored then
        for name in authored.sockets do
            if Contract.IsShutter(name) then names[name] = true end
        end
    end
    local ordered = {}
    for name in names do table.insert(ordered,name) end
    table.sort(ordered)
    for _, name in ordered do
        local definition = Contract.Get(name)
        if definition then table.insert(result,definition) end
    end
    return result
end

return table.freeze(Contract)
