-- Shared immutable contact lookup; server selects, client plays approved refs.
local Data=require(script.Parent:WaitForChild("SoundEnvironmentData"))
local Surface=require(script.Parent:WaitForChild("SurfaceSoundMaterial"))
local banks=Data.combat or {}
local Cues={}
local radii,worldEnabled,worldRows={},{},{}
for mode, bank in pairs(banks) do
    local function collect(ref)
        local cue=Data.cues[ref]
        if not cue then return end
        local radius=0
        for _,variant in ipairs(cue.variants) do
            if variant.volume>0 then radius=math.max(radius,variant.distance) end
        end
        radii[ref]=radius
        return radius
    end
    if bank.actor then collect(bank.actor) end
    worldRows[mode]=Surface.Bindings(bank)
    for _,ref in pairs(worldRows[mode]) do
        if (collect(ref) or 0)>0 then worldEnabled[mode]=true end
    end
end
function Cues.HasWorld(mode)
    return worldEnabled[mode]==true
end
function Cues.Actor(mode)
    local bank=banks[mode]
    return bank and bank.actor or nil
end
function Cues.World(mode,part,material)
    if not Cues.HasWorld(mode) or not part or not material then return nil end
    local source,family=Surface.Classify(part,material,Data.materialCategories)
    local rows=source and worldRows[mode]
    return rows and family and rows[family] or nil
end
function Cues.Get(ref)
    if type(ref)~="string" or not radii[ref] or radii[ref]<=0 then return nil end
    return Data.cues[ref]
end
function Cues.Radius(ref) return Cues.Get(ref) and radii[ref] or 0 end
function Cues.HasMelee()
    return Cues.Radius(Cues.Actor("melee"))>0 or Cues.HasWorld("melee")
end
return table.freeze(Cues)
