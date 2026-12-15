-- Native flame schema shared by Fire Tuner and gameplay. No lifecycle or loops.
local Profile = {}
local prefix = "BlockFire_"
Profile.fields = {
    {"Width", "Particle width · studs", 0.85, 0.05, 0.05, 10},
    {"Height", "Column height · multiplier", 2.2, 0.1, 0.05, 10},
    {"OffsetX", "World offset X", 0, 0.05, -10, 10},
    {"OffsetY", "World offset Y", 0.15, 0.05, -10, 10},
    {"OffsetZ", "World offset Z", 0, 0.05, -10, 10},
    {"Squash", "Particle proportions", 0, 0.1, -3, 3},
    {"Rate", "Rate · particles/sec", 16, 1, 0, 100},
    {"LifetimeMin", "Lifetime min · sec", 0.8, 0.05, 0.05, 5},
    {"LifetimeMax", "Lifetime max · sec", 1.2, 0.05, 0.05, 5},
    {"SpeedMin", "Rise speed min", 0.8, 0.05, 0, 5},
    {"SpeedMax", "Rise speed max", 1.3, 0.05, 0, 5},
    {"SpreadX", "Spread X · degrees", 20, 1, 0, 180},
    {"SpreadZ", "Spread Z · degrees", 20, 1, 0, 180},
    {"Acceleration", "Upward acceleration", 0.8, 0.05, -5, 5},
    {"Drag", "Drag", 0.15, 0.05, 0, 10},
    {"TimeScale", "Time scale", 1, 0.05, 0, 1},
    {"Brightness", "Brightness", 1.5, 0.1, 0, 10},
    {"LightEmission", "Light emission", 0.55, 0.05, 0, 1},
    {"LightInfluence", "Light influence", 0, 0.05, 0, 1},
    {"RotationMin", "Rotation min", -180, 5, -360, 360},
    {"RotationMax", "Rotation max", 180, 5, -360, 360},
    {"RotSpeedMin", "Rotation speed min", -90, 5, -360, 360},
    {"RotSpeedMax", "Rotation speed max", 90, 5, -360, 360},
    {"SizeVariation", "Size variation", 0.15, 0.05, 0, 1},
}
Profile.stages = {
    {"Core", 0, 0.65, 0, Color3.fromRGB(255,255,230)},
    {"Hot", 0.18, 1, 0.05, Color3.fromRGB(255,220,0)},
    {"Fire", 0.40, 0.8, 0.12, Color3.fromRGB(255,105,0)},
    {"Ember", 0.75, 0.35, 0.25, Color3.fromRGB(255,25,0)},
    {"End", 1, 0.08, 1, Color3.fromRGB(120,0,0)},
}
for _, stage in ipairs(Profile.stages) do
    table.insert(Profile.fields, {"Size" .. stage[1], "Size · " .. stage[1], stage[3], 0.05, 0, 3})
    table.insert(Profile.fields, {"Alpha" .. stage[1], "Transparency · " .. stage[1], stage[4], 0.05, 0, 1})
end
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Profile.normalize(data)
    if type(data) ~= "table" then data = {} end
    local result = {}
    for _, field in ipairs(Profile.fields) do
        local value = data[field[1]]
        result[field[1]] = math.clamp(finite(value) and value or field[3], field[5], field[6])
    end
    for _, pair in ipairs({{"LifetimeMin","LifetimeMax"},{"SpeedMin","SpeedMax"},
        {"RotationMin","RotationMax"},{"RotSpeedMin","RotSpeedMax"}}) do
        result[pair[2]] = math.max(result[pair[1]], result[pair[2]])
    end
    for _, stage in ipairs(Profile.stages) do
        local key = "Color" .. stage[1]
        local value = data[key]
        if type(value) == "table" and finite(value[1]) and finite(value[2]) and finite(value[3]) then
            value = Color3.fromRGB(math.clamp(value[1],0,255), math.clamp(value[2],0,255), math.clamp(value[3],0,255))
        end
        result[key] = typeof(value) == "Color3" and value or stage[5]
    end
    return result
end
function Profile.apply(emitter, settings, persistSettings, visualScale)
    local s = Profile.normalize(settings)
    -- Optional gameplay scale is applied after normalization: even a minimum
    -- authored width/height can shrink. Saved settings and world offset stay intact.
    local scale = visualScale or 1
    emitter.Rate = s.Rate
    emitter.Lifetime = NumberRange.new(s.LifetimeMin,s.LifetimeMax)
    emitter.Speed = NumberRange.new(s.SpeedMin*s.Height*scale,s.SpeedMax*s.Height*scale)
    emitter.Acceleration = Vector3.new(0,s.Acceleration*s.Height*scale,0)
    emitter.SpreadAngle = Vector2.new(s.SpreadX,s.SpreadZ)
    emitter.Drag = s.Drag
    emitter.TimeScale = s.TimeScale
    emitter.Brightness = s.Brightness
    emitter.LightEmission = s.LightEmission
    emitter.LightInfluence = s.LightInfluence
    emitter.Rotation = NumberRange.new(s.RotationMin,s.RotationMax)
    emitter.RotSpeed = NumberRange.new(s.RotSpeedMin,s.RotSpeedMax)
    emitter.Squash = NumberSequence.new(s.Squash)
    local sizes, colors, alpha = {}, {}, {}
    for _, stage in ipairs(Profile.stages) do
        local key,t = stage[1],stage[2]
        local size = s.Width*s["Size"..key]*scale
        table.insert(sizes, NumberSequenceKeypoint.new(t,size,size*s.SizeVariation))
        table.insert(colors, ColorSequenceKeypoint.new(t,s["Color"..key]))
        table.insert(alpha, NumberSequenceKeypoint.new(t,s["Alpha"..key]))
    end
    emitter.Size = NumberSequence.new(sizes)
    emitter.Color = ColorSequence.new(colors)
    emitter.Transparency = NumberSequence.new(alpha)
    if persistSettings then
        for key, value in pairs(s) do emitter:SetAttribute(prefix .. key, value) end
    end
    return Vector3.new(s.OffsetX,s.OffsetY,s.OffsetZ)
end
function Profile.configure(emitter, texture)
    emitter.Texture = texture
    emitter:SetAttribute("Game1BlockFire",true)
    emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.None
    emitter.EmissionDirection = Enum.NormalId.Top
    emitter.Orientation = Enum.ParticleOrientation.FacingCamera
    emitter.LockedToPart = true
    emitter.VelocityInheritance = 0
    emitter.WindAffectsDrag = false
end
Profile.textureKey = "Game1BlockFireTexture"
-- Explicit Image ID supplied by the owner; Workspace may override it.
Profile.defaultTexture = "rbxassetid://79775950728556"
function Profile.texture(value)
    if type(value) ~= "string" then return nil end
    local id = value:match("^%s*rbxassetid://([1-9]%d*)%s*$") or value:match("^%s*([1-9]%d*)%s*$")
    return id and "rbxassetid://" .. id or nil
end
local defaults = {
    campfire = {Width=1.35,Height=2.2,Rate=20,OffsetY=0.15},
    fireplace = {Width=0.75,Height=1.1,Rate=12,TimeScale=0.7,OffsetY=0.08},
}
function Profile.key(mode)
    assert(defaults[mode], "Unknown gameplay fire profile")
    return "Game1BlockFireProfile_" .. mode
end
function Profile.load(workspace, http, mode)
    local raw = workspace:GetAttribute(Profile.key(mode))
    if type(raw) == "string" then
        local ok, settings = pcall(http.JSONDecode,http,raw)
        if ok and type(settings) == "table" then return Profile.normalize(settings) end
        warn("[BlockFire] Invalid saved profile: " .. mode)
    end
    return Profile.normalize(defaults[mode])
end
function Profile.serialize(settings)
    local values = Profile.normalize(settings)
    for _, stage in ipairs(Profile.stages) do
        local key = "Color" .. stage[1]
        local c = values[key]
        values[key] = {math.round(c.R*255),math.round(c.G*255),math.round(c.B*255)}
    end
    return values
end
return table.freeze(Profile)
