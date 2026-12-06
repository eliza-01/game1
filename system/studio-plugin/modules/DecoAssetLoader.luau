local Visual = require(script.Parent.StudioLocationVisualAppearance)
local MeshPhysics = require(script.Parent.StudioMeshPhysicsCore)
local RetiredCleanup = require(script.Parent.StudioRetiredColMeshCleanup)
local MeshNames = require(script.Parent.StudioLocationMeshNames)
local Carrier = require(script.Parent.StudioLocationRigCarrier)
local SkinConnection = require(script.Parent.StudioSkinnedMeshConnection)
local PublishedRigNormalize = require(script.Parent.StudioLocationPublishedRigNormalize)
local DecoAssetLoader = {}
DecoAssetLoader.__index = DecoAssetLoader

local function canonicalModel(loaded: Instance): Model
    local imported: Instance = loaded
    local children = loaded:GetChildren()
    if loaded:IsA("Model") and #children == 1 then
        imported = children[1]
        imported.Parent = nil
        loaded:Destroy()
    end
    if imported:IsA("Model") then
        return imported
    end
    local model = Instance.new("Model")
    model.Name = "ImportedDeco"
    imported.Parent = model
    return model
end

local function sanitize(model: Model)
    -- Location assets are static decoration. Animation runtime objects and the
    -- importer-generated InitialPoses cache are not part of the authored asset
    -- and make transient placement clones unnecessarily fragile. Keep Bones,
    -- because a skinned MeshPart can still need its bind skeleton for rendering.
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("Script") or descendant:IsA("LocalScript") or descendant:IsA("AnimationController") or descendant:IsA("Animator") then
            descendant:Destroy()
        elseif descendant:IsA("Folder") and descendant.Name == "InitialPoses" then
            descendant:Destroy()
        elseif descendant:IsA("BasePart") then
            descendant.Anchored = true
            descendant.CanTouch = false
        end
    end
end

function DecoAssetLoader.new(config: any)
    return setmetatable({
        HttpService = config.HttpService,
        AssetService = config.AssetService,
        agentBaseUrl = config.agentBaseUrl,
        agentToken = config.agentToken,
    }, DecoAssetLoader)
end

function DecoAssetLoader:fetchRegistry(): any
    local response = self.HttpService:RequestAsync({
        Url = self.agentBaseUrl .. "/api/location-assets",
        Method = "GET",
        Headers = { ["X-Control-Token"] = self.agentToken },
    })
    if not response.Success then
        error(("Location Assets registry HTTP %d: %s"):format(response.StatusCode, response.Body))
    end
    local decoded = self.HttpService:JSONDecode(response.Body)
    if type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        error("Location Assets registry returned an invalid payload")
    end
    return decoded
end

function DecoAssetLoader:loadPublished(row: any): Model
    if type(row) ~= "table" or tostring(row.status or "") ~= "PUBLISHED" then
        error("DecoManager can load only PUBLISHED location assets")
    end
    local assetId = tonumber(row.model_asset_id)
    if assetId == nil or assetId <= 0 then
        error("selected location asset has no published model Asset ID")
    end

    local loaded: Instance? = nil
    local lastError = ""
    for _ = 1, 6 do
        local ok, value = pcall(function()
            return self.AssetService:LoadAssetAsync(assetId)
        end)
        if ok and value ~= nil then
            loaded = value
            break
        end
        lastError = tostring(value)
        task.wait(0.4)
    end
    if loaded == nil then
        error("could not load location asset " .. tostring(assetId) .. ": " .. lastError)
    end

    local model = canonicalModel(loaded)
    model.Name = tostring(row.slug or "deco_asset")
    sanitize(model)
    -- A static FBX has no Bones and must not acquire a carrier. Legacy static
    -- publications are allowed only after SHA-bound source inspection, then
    -- independently validated against the loaded Roblox Model.
    -- LoadAssetAsync can wrap a valid Blender-authored carrier rig in an inert
    -- RootPart + Motor6D assembly. Normalize only this detached fresh clone;
    -- placed Models are replaced transactionally and are never edited in situ.
    PublishedRigNormalize.Apply(model, row.rigManifest)
    RetiredCleanup.CleanLocation(model)
    local carrier = Carrier.Validate(model, row.rigManifest, row.legacyStaticPublication)
    if carrier then
        -- The outer Roblox Model pivot can belong to an importer wrapper or
        -- a deleted RootPart. It is NOT the authored rig pivot. Capture the
        -- native MeshPart pivot before adjusting the assembly.
        local nativeCarrierPivot = carrier:GetPivot()
        local nativeCarrierOffset = carrier.PivotOffset
        Carrier.Prepare(carrier)
        -- Roblox skinning finds Bones on connected MeshParts within one Model.
        -- Importer Motor6Ds may already form a valid assembly; retain those.
        -- RootPart normalization can also leave disconnected visual/COL parts.
        -- Complete only missing paths on this detached clone, never on Place.
        for _, part in ipairs(model:GetDescendants()) do
            if part:IsA("MeshPart") and part ~= carrier then
                SkinConnection.Connect(model, carrier, part, "LocationSkinWeld")
            end
        end
        -- Promote the actual imported rig_carrier to PrimaryPart without
        -- rebasing its PivotOffset to the unrelated outer Model pivot. Both
        -- DecoManager and Landscape Painter must use this unchanged rig origin.
        model.PrimaryPart = carrier
        if carrier.PivotOffset ~= nativeCarrierOffset
            or carrier:GetPivot() ~= nativeCarrierPivot
            or model:GetPivot() ~= nativeCarrierPivot then
            error("published rig_carrier pivot changed during Location assembly")
        end
    end
    Visual.ApplyModel(model,row)
    MeshPhysics.ApplyLocationModel(model, nil, row.meshOptions)
    MeshPhysics.ApplyLocationSurfaceMaterial(model,row.surfaceMaterial,nil)
    -- Version-2 authored names belong to the immutable publication manifest.
    -- Renaming a visual to the current slug would silently invalidate it.
    return model
end

function DecoAssetLoader:loadForMeshInventory(modelId: string, slug: string): Model
    -- Geometry and Mesh ID inventory are read from immutable published Models.
    -- No separate image publication is performed.
    -- Only historical forensics: older immutable Model publications may have
    -- RootPart and no carrier. No normalization or staging mutation is allowed.
    local id = tonumber(modelId)
    if not id or id <= 0 then error("invalid historical Model ID") end
    local asset = self.AssetService:LoadAssetAsync(id)
    local model = canonicalModel(asset)
    model.Name = slug
    return model
end

-- Only immutable publications with explicitly authored, now-retired COL geometry
-- can have been placed with a connection graph assembled before COL removal.
local function hasRetiredCollider(manifest: any): boolean
    if not Carrier.HasAuthoredManifest(manifest) or manifest.rigKind == "static" then return false end
    for _, part in ipairs(manifest.parts) do
        if part.role == "collider" and RetiredCleanup.IsRetiredName(part.name) then return true end
    end
    return false
end

function DecoAssetLoader:loadHistoricalRigForComparison(modelId: string, slug: string,
    rigManifest: any, rigChoice: string?, compare: ((Model) -> ())?): Model
    -- Compare detached representations of the SAME immutable old publication.
    -- M342 removed COL meshes from already placed rigs without rebuilding the
    -- skin connection graph. A fresh load removes COL first and then completes
    -- that graph. These two valid histories can have different joint trees.
    -- The fallback reproduces the former order, NOT a relaxed hierarchy test.
    if rigChoice~="rig" and rigChoice~="static" and rigChoice~=nil then
        error("invalid historical rig choice; no Place geometry modified")
    end
    local static=rigChoice=="static"
    if not static and type(rigManifest)~="table" then
        error("historical rig manifest unavailable; no Place geometry modified (skinned rig selected)")
    end
    local model = self:loadForMeshInventory(modelId, slug)
    local legacy: Model? = nil
    local good, problem = pcall(function()
        sanitize(model)
        if static then
            -- Explicit operator choice bypasses ONLY historical skeleton checks.
            for _, item in ipairs(model:GetDescendants()) do
                if item:IsA("Bone") or item.Name=="rig_carrier" or item:IsA("WrapLayer")
                    or item:IsA("WrapTarget") or item:IsA("Motor6D") then
                    error("historical publication contains a rig; choose Yes and use its manifest")
                end
            end
            RetiredCleanup.CleanLocation(model)
            return
        end
        PublishedRigNormalize.Apply(model, rigManifest)
        if compare and hasRetiredCollider(rigManifest) then
            -- Save the pre-retirement graph from the same cloud load. The
            -- alternate is assembled only if the ordinary comparison rejects.
            for _, item in ipairs(model:GetDescendants()) do
                if item:IsA("MeshPart") and RetiredCleanup.IsRetiredName(item.Name) then
                    legacy = model:Clone()
                    break
                end
            end
        end
        RetiredCleanup.CleanLocation(model)
        local carrier = Carrier.Validate(model, rigManifest, false)
        if carrier then
            Carrier.Prepare(carrier)
            for _, part in ipairs(model:GetDescendants()) do
                if part:IsA("MeshPart") and part ~= carrier then
                    SkinConnection.Connect(model, carrier, part, "LocationSkinWeld")
                end
            end
            model.PrimaryPart = carrier
        end
    end)
    if not good then
        model:Destroy()
        if legacy then legacy:Destroy() end
        error(tostring(problem))
    end
    if not compare then return model end
    local matched, mismatch = pcall(compare, model)
    if matched then
        if legacy then legacy:Destroy() end
        return model
    end
    model:Destroy()
    if not legacy then error(tostring(mismatch)) end
    local prior = legacy :: Model
    local legacyOK, legacyProblem = pcall(function()
        local carrier = prior:FindFirstChild("rig_carrier")
        if not carrier or not carrier:IsA("MeshPart") then
            error("historical COL rig has no authored carrier")
        end
        -- Reproduce the original placement graph: connect while COL exists,
        -- then remove it exactly as the managed Place migration did. Do not
        -- insert new skin welds after retirement on this comparison-only rig.
        for _, part in ipairs(prior:GetDescendants()) do
            if part:IsA("MeshPart") and part ~= carrier then
                local weldName = if RetiredCleanup.IsRetiredName(part.Name) then "LocationRigWeld" else "LocationSkinWeld"
                SkinConnection.Connect(prior, carrier, part, weldName)
            end
        end
        RetiredCleanup.CleanLocation(prior)
        local verifiedCarrier = Carrier.Validate(prior, rigManifest, false)
        if verifiedCarrier ~= carrier then error("historical COL carrier changed") end
        Carrier.Prepare(carrier)
        prior.PrimaryPart = carrier
        compare(prior)
    end)
    if not legacyOK then
        prior:Destroy()
        error(tostring(mismatch) .. "\n[M766] pre-COL assembly comparison also rejected: " .. tostring(legacyProblem))
    end
    print("[M766][rig-sync] verified pre-COL assembly history · " .. slug .. " · " .. modelId)
    return prior
end

return DecoAssetLoader
