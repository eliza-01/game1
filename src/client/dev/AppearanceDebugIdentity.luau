-- Presentation-only identity. Local LOD representations share the logical
-- owner's key; normal instance names are never used as unique instance IDs.
local Identity = {}
local tags = setmetatable({}, {__mode = "k"})
function Identity.Mark(root, group, key, label)
    tags[root] = {group=group, key=key, label=label}
end
function Identity.HouseKey(path)
    return "house|" .. table.concat(path, ".")
end
function Identity.LocationKey(id)
    return "location|" .. tostring(id)
end
local function slug(node, attr)
    local value = node:GetAttribute(attr)
    if type(value)=="string" and value~="" then return value end
end
function Identity.Resolve(node, world)
    local root = node
    local cursor = node
    while cursor and cursor ~= world do
        local tag = tags[cursor]
        if tag then return tag.group, tag.key, tag.label end
        if cursor:IsA("Model") or cursor:IsA("BasePart") then
            local house = slug(cursor,"Game1RealEstateSlug")
            if house then return "Real Estate / "..house, "house|"..cursor:GetFullName():sub(#world:GetFullName()+2), cursor:GetFullName() end
            local location = slug(cursor,"Game1DecoAssetSlug") or slug(cursor,"LandscapeAssetSlug")
            if location then
                local id=slug(cursor,"Game1DecoInstanceId")
                return "Location / "..location, id and Identity.LocationKey(id) or cursor, cursor:GetFullName()
            end
            local monster = slug(cursor,"MonsterSlug")
            if monster then
                local id=cursor:GetAttribute("MonsterInstanceId")
                return "Monster / "..monster, id and "monster|"..tostring(id) or cursor, cursor:GetFullName()
            end
            local npc = slug(cursor,"NpcSlug")
            if npc then return "NPC / "..npc, cursor, cursor:GetFullName() end
            local character = slug(cursor,"AnimationProfileId")
            if cursor:GetAttribute("CharacterOwnerUserId") ~= nil then
                return "Character / "..(character or "Player"), cursor, cursor:GetFullName()
            end
            if cursor:IsA("Model") or (cursor:IsA("BasePart") and not root:IsA("Model")) then root = cursor end
        end
        cursor = cursor.Parent
    end
    return "Other / "..root.Name, root, root:GetFullName()
end
return table.freeze(Identity)
