-- Actor identity is stable across Alive, recall, LOD and corpse states.
-- World raycasts must never turn an actor's presentation into a damage surface.
local Policy = {}

function Policy.ActorAncestor(part: Instance?): Model?
    local cursor = part
    while cursor do
        if cursor:IsA("Model") and (cursor:GetAttribute("Game1MonsterRuntime") == true
            or cursor:GetAttribute("Game1NpcRuntime") == true
            or cursor:GetAttribute("CharacterOwnerUserId") ~= nil
            or cursor:GetAttribute("Damageable") ~= nil) then
            return cursor
        end
        cursor = cursor.Parent
    end
    return nil
end

function Policy.CanEmbed(part: BasePart?, target: Model?): boolean
    if not part or not part.Parent then return false end
    local actor = Policy.ActorAncestor(part)
    if target then
        return target.Parent ~= nil and actor == target and part:IsDescendantOf(target)
    end
    return actor == nil
end

return table.freeze(Policy)
