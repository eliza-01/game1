-- Shared immutable contact lookup; server selects, client plays approved refs.
local Data=require(script.Parent:WaitForChild("SoundEnvironmentData"))
local Surface=require(script.Parent:WaitForChild("SurfaceSoundMaterial"))
local banks=Data.combat or {}
local Cues={}
-- Actual equipped class, never the animation set (axe shares sword 1hs).
local profiles=table.freeze({
    sword="slash", bigsword="slash", dualswords="slash", axe="slash",
    hands="blunt", hammer="blunt", mace="blunt", club="blunt",
    dagger="pierce", spear="pierce", bow="pierce",
})
function Cues.Profile(weaponType)
    if weaponType==nil or weaponType=="" then return "blunt" end
    return profiles[weaponType]
end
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
    if mode=="blunt" and bank.ore then collect(bank.ore) end
    worldRows[mode]=Surface.Bindings(bank)
    for _,ref in pairs(worldRows[mode]) do
        if (collect(ref) or 0)>0 then worldEnabled[mode]=true end
    end
end
function Cues.HasWorld(mode)
    return worldEnabled[mode]==true
end
function Cues.Ore()
    local bank=banks.blunt
    local ref=bank and bank.ore
    return ref and (radii[ref] or 0)>0 and ref or nil
end
function Cues.Actor(mode)
    local bank=banks[mode]
    return bank and bank.actor or nil
end
function Cues.World(mode,part,material)
    if not Cues.HasWorld(mode) or not part or not material then return nil end
    local source,family=Surface.Classify(part,material,Data.materialCategories)
    local rows=source and worldRows[mode]
    local ref=rows and family and rows[family]
    return ref and (radii[ref] or 0)>0 and ref or nil
end
function Cues.Get(ref)
    if type(ref)~="string" or not radii[ref] or radii[ref]<=0 then return nil end
    return Data.cues[ref]
end
function Cues.Radius(ref) return Cues.Get(ref) and radii[ref] or 0 end
local hasContacts=Cues.Ore()~=nil
for mode in pairs(banks) do
    if Cues.Radius(Cues.Actor(mode))>0 or Cues.HasWorld(mode) then
        hasContacts=true
        break
    end
end
function Cues.HasContacts() return hasContacts end
function Cues.WarmCues()
    local refs, seen = {}, {}
    -- Prioritize wood/slash (the first gathering loop) ahead of the other configured contacts.
    local slash = banks.slash
    local wood = slash and worldRows.slash and worldRows.slash.wood
    if wood and Cues.Get(wood) then refs[1]=wood;seen[wood]=true end
    local rest={}
    for ref, radius in pairs(radii) do
        if radius>0 and not seen[ref] then rest[#rest+1]=ref end
    end
    table.sort(rest)
    for _,ref in ipairs(rest) do refs[#refs+1]=ref end
    local result={}
    for _,ref in ipairs(refs) do result[#result+1]=Cues.Get(ref) end
    return result
end
return table.freeze(Cues)
