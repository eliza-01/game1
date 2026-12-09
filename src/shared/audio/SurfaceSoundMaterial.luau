-- One contact classifier for run steps and confirmed melee/bow contacts.
-- Native Material is authoritative only on Terrain and unmanaged BaseParts.
local Resolver = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LocationSurfaceMaterialResolver"))
local Surface = {}
-- Complete Enum.Material policy. false = deliberately no matching sound family.
-- Defaults mirror authoring NATIVE_DEFAULTS (checked by M800g). Optional
-- overrides apply only to native contacts, never managed technical colliders.
local ROBLOX = table.freeze({
    Ground="ground", Mud="ground", Grass="grass", LeafyGrass="grass",
    Snow="snow", Ice="snow", Glacier="snow", Sand="sand", Salt="sand",
    Rock="stone", Slate="stone", Basalt="stone", CrackedLava="stone",
    Limestone="stone", Sandstone="ground", Granite="stone", Marble="stone",
    Concrete="stone", Brick="stone", Cobblestone="stone", Pavement="stone", Pebble="stone",
    Asphalt="stone", CeramicTiles="stone", ClayRoofTiles="stone", RoofShingles="stone", Plaster="stone",
    Metal="metal", CorrodedMetal="metal", DiamondPlate="metal", Foil="metal",
    Wood="wood", WoodPlanks="wood",
    Plastic=false, SmoothPlastic=false, Neon=false, Fabric=false, Glass=false,
    ForceField=false, Air=false, Water=false, Cardboard=false, Carpet=false,
    Leather=false, Rubber=false,
})
local AUTHORED = table.freeze({
    soil="ground", grass="grass", foliage="grass", snow="snow", ice="snow", sand="sand",
    stone="stone", rock="stone", concrete="stone", brick="stone", metal="metal", wood="wood",
    default=false, glass=false, plastic=false, fabric=false,
})
local function nativeFamily(material, overrides, source)
    if not material then return nil end
    local name=material.Name
    -- Older M800g/h generated data uses one flat map. New maps are independent;
    -- a missing source uses defaults, never the other source's overrides.
    if overrides and (overrides.terrain~=nil or overrides.parts~=nil) then
        overrides=overrides[source]
    end
    if overrides then
        local family=overrides[name]
        if family~=nil then return family~="" and family or nil end
    end
    return ROBLOX[name] or nil
end
function Surface.Classify(part, material, overrides)
    if not part then return nil end
    if part:IsA("Terrain") then return "terrain", nativeFamily(material, overrides, "terrain") end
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
    return "assets", nativeFamily(material, overrides, "parts")
end
-- Migration read only: old generated modules can survive until the next
-- Control Center export. New projections contain only `surface`.
function Surface.Bindings(bank)
    -- Old generated banks may still use the Earth key until the next export.
    local rows={}
    local function merge(bankRows)
        if not bankRows then return end
        for family, ref in pairs(bankRows) do
            if family~="earth" then rows[family]=ref end
        end
        if bankRows.earth and not bankRows.ground then rows.ground=bankRows.earth end
    end
    if bank.surface then merge(bank.surface) else merge(bank.assets);merge(bank.terrain) end
    return rows
end
return table.freeze(Surface)
