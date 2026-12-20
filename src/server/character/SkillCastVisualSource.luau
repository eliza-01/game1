-- Replicate only passive geometry of the approved, locally synced cast prop.
local Weapons = require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponEquipService"))
local Source = {}

local function stripIdentity(node)
    for name in pairs(node:GetAttributes()) do node:SetAttribute(name, nil) end
    for _, tag in ipairs(node:GetTags()) do node:RemoveTag(tag) end
end

local function preparePart(part, pivot)
    local copy = assert(part:Clone(), "cast sword part not archivable")
    stripIdentity(copy)
    for _, child in ipairs(copy:GetChildren()) do
        if child:IsA("DataModelMesh") then
            child:ClearAllChildren()
            stripIdentity(child)
            if child:IsA("SpecialMesh") then
                child.TextureId = ""
                child.VertexColor = Vector3.one
            end
        else
            child:Destroy()
        end
    end
    if copy:IsA("MeshPart") then copy.TextureID = "" end
    copy.CFrame = pivot:ToObjectSpace(part.CFrame)
    copy.Anchored, copy.CanCollide, copy.CanTouch, copy.CanQuery = true, false, false, false
    copy.CastShadow, copy.Reflectance = false, 0
    copy.Material, copy.MaterialVariant = Enum.Material.Neon, ""
    copy.LocalTransparencyModifier = 0
    return copy
end

function Source.Publish(replicated, weaponSlug)
    local folder = replicated:FindFirstChild("Game1SkillVisuals")
    if folder and folder:FindFirstChild(weaponSlug) then return end
    local model, grip = Weapons.CloneCanonicalVisual(weaponSlug)
    if not model or not grip then
        warn("[game1][skills] cast prop unavailable; verify the synced weapon template: " .. weaponSlug)
        return
    end
    local visual = Instance.new("Model")
    visual.Name = weaponSlug
    local ok, ready = pcall(function()
        local pivot = model:GetPivot()
        visual:SetAttribute("GripFromPivot", pivot:ToObjectSpace(grip.WorldCFrame))
        local count = 0
        for _, part in ipairs(model:GetDescendants()) do
            if part:IsA("BasePart") and part.Transparency < 1 then
                if count >= 16 then return false end
                local copy = preparePart(part, pivot)
                copy.Parent = visual
                count += 1
            end
        end
        return count > 0
    end)
    model:Destroy()
    if not ok or not ready then
        visual:Destroy()
        if not ok then warn("[game1][skills] cast sword source: " .. tostring(ready)) end
        return
    end
    if folder then
        visual.Parent = folder
    else
        local container = Instance.new("Folder")
        container.Name = "Game1SkillVisuals"
        visual.Parent = container
        container.Parent = replicated
    end
end

return table.freeze(Source)
