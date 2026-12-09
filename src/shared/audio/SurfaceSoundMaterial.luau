-- One contact classifier for run steps and confirmed melee/bow contacts.
-- Native Material is authoritative only on Terrain and unmanaged BaseParts.
local Resolver = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LocationSurfaceMaterialResolver"))
local Surface = {}
-- Complete Enum.Material policy. false = deliberately no matching sound family.
-- Keep technical Plastic/SmoothPlastic and unsupported acoustic families out of
-- the seven groups; do not silently make a plastic collider sound like stone.
local ROBLOX = table.freeze({
    Ground="earth", Mud="earth", Grass="grass", LeafyGrass="grass",
    Snow="snow", Ice="snow", Glacier="snow", Sand="sand", Salt="sand",
    Rock="stone", Slate="stone", Basalt="stone", CrackedLava="stone",
    Limestone="stone", Sandstone="stone", Granite="stone", Marble="stone",
    Concrete="stone", Brick="stone", Cobblestone="stone", Pavement="stone", Pebble="stone",
    Asphalt="stone", CeramicTiles="stone", ClayRoofTiles="stone", RoofShingles="stone", Plaster="stone",
    Metal="metal", CorrodedMetal="metal", DiamondPlate="metal", Foil="metal",
    Wood="wood", WoodPlanks="wood",
    Plastic=false, SmoothPlastic=false, Neon=false, Fabric=false, Glass=false,
    ForceField=false, Air=false, Water=false, Cardboard=false, Carpet=false,
    Leather=false, Rubber=false,
})
local AUTHORED = table.freeze({
    soil="earth", grass="grass", foliage="grass", snow="snow", ice="snow", sand="sand",
    stone="stone", rock="stone", concrete="stone", brick="stone", metal="metal", wood="wood",
    default=false, glass=false, plastic=false, fabric=false,
})
function Surface.Classify(part, material)
    if not part then return nil end
    if part:IsA("Terrain") then return "terrain", material and ROBLOX[material.Name] or nil end
    if not part:IsA("BasePart") then return nil end
    -- Bodies are not environment surfaces. Never use their technical material.
    local collisionGroup=part.CollisionGroup
    if collisionGroup=="Game1ActorBodies" or collisionGroup=="Game1NonPlayerBodies" or collisionGroup=="Game1MonsterBodies" then return nil end
    local asset, hasIdentity=Resolver.ForHit(part)
    if asset then return "assets", AUTHORED[asset.material] or nil end
    -- Unknown/stale registry identity must not masquerade as an ordinary Part.
    if hasIdentity then return "assets", nil end
    local semantic=part:GetAttribute("Game1LocationSurfaceMaterial")
    if semantic~=nil then return "assets", AUTHORED[semantic] or nil end
    if part:GetAttribute("Game1LocationCollisionOwned")==true or part:GetAttribute("Game1HouseCollisionOwned")==true then
        return "assets", nil
    end
    -- Hand-built Parts, MeshParts, unions, etc. use their actual contact Material.
    -- All contact sources share the same audio bank; no registration or extra ray required.
    return "assets", material and ROBLOX[material.Name] or nil
end
-- Migration read only: old generated modules can survive until the next
-- Control Center export. New projections contain only `surface`.
function Surface.Bindings(bank)
    if bank.surface then return bank.surface end
    local rows={}
    for family, ref in pairs(bank.assets or {}) do rows[family]=ref end
    for family, ref in pairs(bank.terrain or {}) do rows[family]=ref end
    return rows
end
return table.freeze(Surface)
