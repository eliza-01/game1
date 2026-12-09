-- Contact sound categories are deliberately coarser than Roblox materials.
-- Location semantic material is authoritative on technical collision Parts.
local Resolver = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LocationSurfaceMaterialResolver"))
local Surface = {}
local ROBLOX = {
    Ground="earth", Mud="earth", Grass="grass", LeafyGrass="grass",
    Snow="snow", Ice="snow", Glacier="snow", Sand="sand",
    Rock="stone", Slate="stone", Basalt="stone", CrackedLava="stone",
    Limestone="stone", Sandstone="stone", Granite="stone", Marble="stone",
    Concrete="stone", Brick="stone", Cobblestone="stone", Pavement="stone", Pebble="stone",
    Metal="metal", CorrodedMetal="metal", DiamondPlate="metal", Foil="metal",
    Wood="wood", WoodPlanks="wood",
}
local AUTHORED = {
    soil="earth", grass="grass", foliage="grass", snow="snow", ice="snow", sand="sand",
    stone="stone", rock="stone", concrete="stone", brick="stone", metal="metal", wood="wood",
}
function Surface.Classify(part, material)
    if not part then return nil end
    if part:IsA("Terrain") then return "terrain", ROBLOX[material.Name] end
    if not part:IsA("BasePart") then return nil end
    -- Bodies are not environment surfaces. Never use their technical material.
    local collisionGroup=part.CollisionGroup
    if collisionGroup=="Game1ActorBodies" or collisionGroup=="Game1NonPlayerBodies" or collisionGroup=="Game1MonsterBodies" then return nil end
    local asset=Resolver.ForHit(part)
    local semantic=asset and asset.material or part:GetAttribute("Game1LocationSurfaceMaterial")
    if semantic and semantic~="default" then return "assets", AUTHORED[semantic] end
    -- Unclassified primitive colliders (including house colliders) must not
    -- inherit a guessed nearby visual mesh. An explicitly assigned physical
    -- material can still classify an ordinary world part or collider.
    return "assets", ROBLOX[material.Name]
end
return table.freeze(Surface)
