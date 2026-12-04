local SystemFolders = require(script.Parent.WorkspaceSystemFolders)
-- Explicit per-placement appearance ownership; never inferred from folder names.
local Physics = require(script.Parent.StudioMeshPhysicsCore)
local Carrier = require(script.Parent.StudioLocationRigCarrier)
local Extra = {}
local ATTRIBUTE = "Game1AppearanceOverride"

function Extra.Owner(instance)
    local cursor = instance
    while cursor and cursor ~= workspace do
        if cursor:IsA("Model") then
            if cursor:GetAttribute("Game1RealEstateSlug") ~= nil
                or cursor:GetAttribute("LandscapeAuthoringTool") == "Game1LandscapePainter"
                or cursor:GetAttribute("AuthoringTool") == "Game1LandscapePainter"
                or cursor:FindFirstChildOfClass("PackageLink") then return nil end
            local slug = cursor:GetAttribute("Game1DecoAssetSlug")
            local id = cursor:GetAttribute("Game1DecoInstanceId")
            if slug ~= nil or id ~= nil then
                if type(slug) == "string" and slug ~= "" and type(id) == "string" and id ~= "" then
                    return cursor
                end
                return nil
            end
        end
        cursor = cursor.Parent
    end
    return nil
end

function Extra.Enabled(instance)
    local owner = Extra.Owner(instance)
    return owner ~= nil and owner:GetAttribute(ATTRIBUTE) == true
end

local function visuals(root)
    local parts = {}
    for _, part in ipairs(root:GetDescendants()) do
        if part:IsA("MeshPart") and not Carrier.IsCarrier(part) and not Physics.IsCollider(part.Name)
            and part:GetAttribute("Game1DecoPhysicsOnly") ~= true then
            table.insert(parts, part)
        end
    end
    return parts
end

function Extra.Describe(parts)
    local rows = {}
    for _, part in ipairs(parts) do
        table.insert(rows, {name=part.Name, material=part.Material.Name,
            color="#"..part.Color:ToHex():upper(), texture=part.TextureID,
            materialVariant=part.MaterialVariant,
            surfaceAppearance=part:FindFirstChildOfClass("SurfaceAppearance") ~= nil})
    end
    table.sort(rows, function(a,b)
        return (a.name..a.material..a.color..a.texture..a.materialVariant..tostring(a.surfaceAppearance))
            < (b.name..b.material..b.color..b.texture..b.materialVariant..tostring(b.surfaceAppearance))
    end)
    return rows
end

-- Only detached incoming geometry is edited. Match unique visual names, not
-- array order or changing Mesh IDs. Ambiguous changes require explicit review.
function Extra.CopyToIncoming(old, incoming)
    if not Extra.Enabled(old) then return end
    local function byName(model)
        local result = {}
        for _, part in ipairs(visuals(model)) do
            if result[part.Name] then error("Extra: duplicate visual name "..part.Name) end
            result[part.Name] = part
        end
        return result
    end
    local before, after = byName(old), byName(incoming)
    for name in pairs(before) do
        if not after[name] then error("Extra: incoming visual missing "..name) end
    end
    for name in pairs(after) do
        if not before[name] then error("Extra: new visual requires appearance review "..name) end
    end
    for name, part in pairs(after) do
        local source = before[name]
        part.Material = source.Material
        part.MaterialVariant = source.MaterialVariant
        part.Color = source.Color
        part.TextureContent = source.TextureContent
        for _, child in ipairs(part:GetChildren()) do
            if child:IsA("SurfaceAppearance") then child:Destroy() end
        end
        for _, child in ipairs(source:GetChildren()) do
            if child:IsA("SurfaceAppearance") then
                local clone = child:Clone()
                if not clone then error("Extra: SurfaceAppearance cannot be cloned "..name) end
                clone.Parent = part
            end
        end
        for _, attr in ipairs({"Game1DecoAppearanceMode", "Game1DecoVisualMaterial", "Game1DecoVisualColor"}) do
            part:SetAttribute(attr, source:GetAttribute(attr))
        end
    end
end

function Extra.Install(toolbar, selection, runService, history)
    local function bind(id, tooltip, enabled)
        local button = toolbar:CreateButton(id, tooltip, "", id)
        button.Click:Connect(function()
            if runService:IsRunning() then warn("[game1] Extra: Studio Edit required") return end
            local targets = {}
            local authoring = SystemFolders.Find(workspace, "Game1Authoring")
            local camera = workspace.CurrentCamera
            local function eligible(item)
                return item:IsDescendantOf(workspace)
                    and not (authoring and (item == authoring or item:IsDescendantOf(authoring)))
                    and not (camera and (item == camera or item:IsDescendantOf(camera)))
            end
            for _, item in ipairs(selection:Get()) do
                if eligible(item) then
                    local owner = Extra.Owner(item)
                    if owner then targets[owner] = true
                    else
                        for _, child in ipairs(item:GetDescendants()) do
                            if eligible(child) and child:IsA("Model") and Extra.Owner(child) == child then targets[child] = true end
                        end
                    end
                end
            end
            local changed = {}
            for model in pairs(targets) do
                if type(model:GetAttribute("Game1DecoInstanceId")) == "string"
                    and model:GetAttribute("Game1DecoInstanceId") ~= ""
                    and (model:GetAttribute(ATTRIBUTE) == true) ~= enabled then
                    table.insert(changed, model)
                end
            end
            if #changed == 0 then warn("[game1] Extra: select registered Location placement(s)") return end
            local recording = history:TryBeginRecording(id, id)
            if not recording then warn("[game1] Extra: Undo recording unavailable") return end
            for _, model in ipairs(changed) do
                model:SetAttribute(ATTRIBUTE, enabled and true or nil)
                if not enabled then
                    -- MaterialVariant has no catalog field; Standard uses native material.
                    for _, part in ipairs(visuals(model)) do part.MaterialVariant = "" end
                end
            end
            history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
            print("[game1] "..id..": "..#changed.." placements; Scan Place again"..(enabled and "" or "; Sync restores catalog appearance"))
        end)
    end
    bind("Set Extra", "Preserve authored placement appearance", true)
    bind("Restore Standard", "Return appearance ownership to catalog; Scan and Sync", false)
end

return table.freeze(Extra)
