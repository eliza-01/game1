-- Existing server warp owners call Mark after moving a live character.
-- Replicated revision invalidates client distance samples independently of camera.
local Warp={Attribute="Game1WorldWarpRevision"}
function Warp.Mark(character)
    character:SetAttribute(Warp.Attribute,(character:GetAttribute(Warp.Attribute) or 0)+1)
end
return table.freeze(Warp)
