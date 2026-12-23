-- Presentation facade: one placed role owns independent NPC services.
--!strict
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local Service = {}
function Service.Payload(roleId: string?, actorKey: string?): any?
    local role = roleId and Catalog.roles[roleId]
    if not role then return nil end
    local actions = {}
    if role.shopId then table.insert(actions,{type="open_shop",shopId=role.shopId}) end
    if role.bufferId then table.insert(actions,{type="open_buffer",bufferId=role.bufferId}) end
    return {roleId=roleId,nameKey=role.nameKey,actorKey=actorKey,actions=actions}
end
return table.freeze(Service)
