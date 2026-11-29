--!strict
-- The placed Location campfire has two actual FBX sockets. Only fire_socket
-- owns interaction and AIM ranges; cooking_pot_01_socket is a mount marker.
-- Debug attributes are player-local and never mutate authored Bone geometry.
local Contract = {}
local fire = table.freeze({
    name = "fire_socket", role = "campfire", action = "Разжечь огонь",
    interact = true,
})
local pot = table.freeze({
    name = "cooking_pot_01_socket", role = "pot_mount", action = "HEAD · котёл",
    interact = false,
})
Contract.Fire = fire
Contract.Pot = pot
Contract.Definitions = table.freeze({fire, pot})

function Contract.Get(name: string): any?
    if name == fire.name then return fire end
    if name == pot.name then return pot end
    return nil
end

return table.freeze(Contract)
