-- M723: authored Firefly marker lifecycle. The marker is metadata only;
-- Edit preview and BoneOrbController remain the two existing renderers.
return function(CollectionService)
    local Orb = {}
    local NAME, TAG = "Game1OrbEffect", "Game1LightOrb"
    local fields = {
        {"Radius", "radius", 0.22, 0.06, 1.5},
        {"Brightness", "brightness", 1.65, 0, 8},
        {"Range", "range", 33.5, 0, 60},
        {"Lift", "lift", 0.4, -3, 6},
        {"BobAmplitude", "bobAmplitude", 0.12, 0, 2},
        {"BobFrequency", "bobFrequency", 0.35, 0, 3},
        {"Drift", "drift", 0.08, 0, 2},
        {"RoamRadius", "roamRadius", 0.8, 0, 10},
        {"RoamSpeed", "roamSpeed", 0.5, 0.05, 3},
    }
    local defaultColor = Color3.fromRGB(255, 224, 145)
    local function number(value, field)
        local n = tonumber(value)
        if not n or n ~= n or math.abs(n) == math.huge then n = field[3] end
        return math.clamp(n, field[4], field[5])
    end
    local function color(value)
        if typeof(value) == "Color3" then return value end
        if type(value) == "table" and #value == 3 then
            for i = 1, 3 do
                if type(value[i]) ~= "number" or value[i] ~= value[i] then return defaultColor end
            end
            return Color3.fromRGB(math.clamp(value[1],0,255),math.clamp(value[2],0,255),math.clamp(value[3],0,255))
        end
        return defaultColor
    end
    local function markers(bone)
        local list, preferred = {}, nil
        if not bone then return list, preferred end
        for _, child in ipairs(bone:GetChildren()) do
            if child.ClassName == "Attachment" and (child.Name == NAME or CollectionService:HasTag(child,TAG)) then
                table.insert(list, child)
                if child.Name == NAME then preferred = child end
            end
        end
        return list, preferred or list[1]
    end
    function Orb.find(bone)
        local _, preferred = markers(bone)
        return preferred
    end
    function Orb.registered(marker)
        return marker ~= nil and CollectionService:HasTag(marker,TAG)
    end
    function Orb.capture(marker)
        if not marker then return nil end
        local c = color(marker:GetAttribute("Color"))
        local result = {
            enabled = marker:GetAttribute("Enabled") ~= false,
            lightEnabled = marker:GetAttribute("LightEnabled") == true,
            shadows = marker:GetAttribute("Shadows") == true,
            color = {math.round(c.R*255),math.round(c.G*255),math.round(c.B*255)},
        }
        for _, field in ipairs(fields) do result[field[2]] = number(marker:GetAttribute(field[1]),field) end
        return result
    end
    local function ensure(bone, profile)
        local list, marker = markers(bone)
        -- Refuse to destroy unrelated authored children in a malformed marker.
        for _, item in ipairs(list) do
            if item ~= marker then assert(#item:GetChildren() == 0, "Duplicate Firefly contains children; inspect it before repair") end
        end
        if not marker then
            marker = Instance.new("Attachment")
            marker.Name = NAME
        end
        marker.Archivable = true
        -- Complete snapshot. Missing legacy values use defaults, never stale
        -- values from the previous preset. Optional PointLight stays opt-in.
        for _, field in ipairs(fields) do marker:SetAttribute(field[1],number(profile[field[2]],field)) end
        marker:SetAttribute("Color", color(profile.color))
        marker:SetAttribute("Shadows", profile.shadows == true)
        marker:SetAttribute("LightEnabled", profile.lightEnabled == true)
        marker:SetAttribute("Enabled", profile.enabled ~= false)
        if not CollectionService:HasTag(marker,TAG) then CollectionService:AddTag(marker,TAG) end
        if marker.Parent ~= bone then marker.Parent = bone end
        for _, item in ipairs(list) do if item ~= marker then item:Destroy() end end
        return marker
    end
    function Orb.create(bone)
        local marker = Orb.find(bone)
        local profile = Orb.capture(marker) or {}
        profile.enabled = true -- explicit Create always reactivates existing marker
        return ensure(bone,profile)
    end
    function Orb.apply(bone,profile)
        assert(type(profile) == "table", "Invalid Firefly preset")
        return ensure(bone,profile)
    end
    function Orb.remove(bone)
        local list = markers(bone)
        for _, item in ipairs(list) do
            assert(#item:GetChildren() == 0, "Firefly marker contains authored children; inspect it before removal")
        end
        for _, item in ipairs(list) do item:Destroy() end
    end
    return Orb
end
