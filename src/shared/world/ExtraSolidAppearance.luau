-- Per-placement appearance, independent of published geometry and streaming.
-- No scheduler, prototype clones, or registry mutation in this module.
local Extra = {}

local function validUnit(v)
    return type(v) == "number" and v >= 0 and v <= 1
end

local function material(name)
    if type(name) ~= "string" or name == "ForceField" or name == "Air" or name == "Water" then return nil end
    local ok, value = pcall(function() return Enum.Material[name] end)
    if ok then return value end
    return nil
end

local function validStyle(style)
    if type(style) ~= "table" or not material(style.material)
        or type(style.color) ~= "table" or #style.color ~= 3
        or not validUnit(style.color[1]) or not validUnit(style.color[2]) or not validUnit(style.color[3])
        or type(style.materialVariant) ~= "string" or #style.materialVariant > 1200
        or not validUnit(style.transparency) or not validUnit(style.reflectance)
        or type(style.doubleSided) ~= "boolean" or type(style.castShadow) ~= "boolean" then return false end
    return true
end

function Extra.Validate(profile, components)
    if type(profile) ~= "table" then return false end
    if profile.uniform ~= nil then
        return profile.parts == nil and validStyle(profile.uniform)
    end
    if type(profile.parts) ~= "table" or not components then return false end
    local count = 0
    for name, style in pairs(profile.parts) do
        if type(name) ~= "string" or name == "" or not validStyle(style) then return false end
        count += 1
    end
    if count ~= #components then return false end
    for _, component in ipairs(components) do
        if not profile.parts[component.name] then return false end
    end
    return true
end

-- The caller supplies the existing LOD assembly name mapper. A uniform solid
-- can safely cover a merged mesh; distinct materials require a verified name.
function Extra.Resolve(profile, mesh, reduced, appearanceName)
    if profile.uniform then return profile.uniform end
    local name = mesh.Name
    if reduced then name = appearanceName(mesh, profile.parts) end
    return name and profile.parts[name] or nil
end

-- A multi-material LOD must cover every original part, not just match the
-- first surviving name. A merged mesh with one surviving name is unsafe.
function Extra.CanReduce(profile, metadata, appearanceName)
    if profile.uniform then return true end
    if not metadata or not metadata.parts then return false end
    local covered = {}
    for _, descriptor in ipairs(metadata.parts) do
        local name = appearanceName(descriptor.source, profile.parts)
        if not name or covered[name] then return false end
        covered[name] = true
    end
    for name in pairs(profile.parts) do
        if not covered[name] then return false end
    end
    return true
end

function Extra.Apply(mesh, style)
    assert(style, "Extra LOD has no matching authored material; retain FULL")
    mesh.Material = Enum.Material[style.material]
    mesh.Color = Color3.new(table.unpack(style.color))
    mesh.MaterialVariant = style.materialVariant
    mesh.TextureContent = Content.none
    for _, child in ipairs(mesh:GetChildren()) do
        if child:IsA("SurfaceAppearance") then child:Destroy() end
    end
    mesh.Transparency = style.transparency
    mesh.Reflectance = style.reflectance
    mesh.DoubleSided = style.doubleSided
    mesh.CastShadow = style.castShadow
end

local function same(a, b)
    return a.material == b.material and a.materialVariant == b.materialVariant
        and a.color[1] == b.color[1] and a.color[2] == b.color[2] and a.color[3] == b.color[3]
        and a.transparency == b.transparency and a.reflectance == b.reflectance
        and a.doubleSided == b.doubleSided and a.castShadow == b.castShadow
end

-- Studio Preview uses the same restricted solid contract as compilation.
-- This is captured only when its existing inventory is reconciled.
function Extra.Capture(parts)
    local styles, first, uniform = {}, nil, true
    for mesh in pairs(parts) do
        if styles[mesh.Name] or mesh.TextureID ~= "" or mesh.TextureContent ~= Content.none
            or mesh:FindFirstChildOfClass("SurfaceAppearance") then return nil end
        local style = {material=mesh.Material.Name, color={mesh.Color.R, mesh.Color.G, mesh.Color.B},
            materialVariant=mesh.MaterialVariant, transparency=mesh.Transparency,
            reflectance=mesh.Reflectance, doubleSided=mesh.DoubleSided, castShadow=mesh.CastShadow}
        if not validStyle(style) then return nil end
        styles[mesh.Name] = style
        if not first then first = style elseif not same(first, style) then uniform = false end
    end
    if not first then return nil end
    if uniform then return {uniform=first} end
    return {parts=styles}
end

return table.freeze(Extra)
