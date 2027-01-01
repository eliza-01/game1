-- Studio model-sync command: validates and imports Character, Monster/NPC and Weapon models.
-- Transport/AssetService dependencies are passed by the Game1Bridge composition root.
local CharacterTemplate = require(script.Parent.CharacterTemplate)
local StudioRealEstateModel = require(script.Parent.StudioRealEstateModel)
local StudioRealEstatePartSync = require(script.Parent.StudioRealEstatePartSync)
local StudioTextureAppearance = require(script.Parent.StudioTextureAppearance)

return function(services)
    local AssetService = services.AssetService
    local HttpService = services.HttpService
    local ServerStorage = services.ServerStorage
    local BRIDGE_URL = services.bridgeUrl
    local BRIDGE_TOKEN = services.bridgeToken

    local function validSegment(value: any): string
        local segment = tostring(value or "")
        if segment == "" or segment == "." or segment == ".." or segment:find("[/\\]") then
            error("invalid ServerStorage path segment")
        end
        return segment
    end

    local function modelLoadDestination(folders: { any }, created: {Folder}): Instance
        local node: Instance = ServerStorage
        for _, raw in ipairs(folders) do
            local name = validSegment(raw)
            local child = node:FindFirstChild(name)
            if child == nil then
                child = Instance.new("Folder")
                child.Name = name
                child.Parent = node
                table.insert(created, child)
            elseif not child:IsA("Folder") then
                error("ServerStorage destination contains a non-Folder named " .. name)
            end
            node = child
        end
        return node
    end

    local function modelRigStats(root: Instance): any
        local stats = {
            baseParts = 0,
            bones = 0,
            boneNames = {},
            motor6Ds = 0,
            hasRootPart = false,
            rootPartClass = "",
        }
        local instances = { root }
        for _, descendant in root:GetDescendants() do
            table.insert(instances, descendant)
        end
        for _, instance in instances do
            if instance:IsA("BasePart") then
                stats.baseParts += 1
                if instance.Name == "RootPart" then
                    stats.hasRootPart = true
                    stats.rootPartClass = instance.ClassName
                end
            elseif instance:IsA("Bone") then
                stats.bones += 1
                table.insert(stats.boneNames, instance.Name)
            elseif instance:IsA("Motor6D") then
                stats.motor6Ds += 1
            end
        end
        table.sort(stats.boneNames)
        return stats
    end

    local function validateCharacterRig(root: Instance): any
        local stats = modelRigStats(root)
        if stats.baseParts <= 0 then
            error("character model contains no BasePart geometry")
        end
        if stats.bones + stats.motor6Ds <= 0 then
            error("character mode requires an articulated rig with Bone or Motor6D instances")
        end
        return stats
    end

    local function canonicalRigModel(imported: Instance): Model
        if imported:IsA("Model") then
            return imported
        end
        local model = Instance.new("Model")
        model.Name = "ImportedRig"
        imported.Parent = model
        return model
    end

    local function ensureCharacterHost(wrapper: Model, importedRig: Instance): Animator
        local host = wrapper:FindFirstChildOfClass("AnimationController")
        if host == nil then
            host = importedRig:FindFirstChildWhichIsA("AnimationController", true)
            if host ~= nil then
                host.Parent = wrapper
            else
                host = Instance.new("AnimationController")
                host.Name = "AnimationController"
                host.Parent = wrapper
            end
        end

        local duplicateHosts = {}
        for _, descendant in wrapper:GetDescendants() do
            if descendant:IsA("AnimationController") and descendant ~= host then
                table.insert(duplicateHosts, descendant)
            end
        end
        for _, duplicate in duplicateHosts do
            duplicate:Destroy()
        end

        local animator = host:FindFirstChildOfClass("Animator")
        if animator == nil then
            animator = Instance.new("Animator")
            animator.Name = "Animator"
            animator.Parent = host
        end
        local duplicateAnimators = {}
        for _, descendant in host:GetDescendants() do
            if descendant:IsA("Animator") and descendant ~= animator then
                table.insert(duplicateAnimators, descendant)
            end
        end
        for _, duplicate in duplicateAnimators do
            duplicate:Destroy()
        end
        return animator :: Animator
    end

    local function placeCharacterRig(importedRig: Model, destination: Instance, wrapperName: string, assetId: number): (Model, any, any)
        wrapperName = validSegment(wrapperName)
        local stats = validateCharacterRig(importedRig)
        local existing = destination:FindFirstChild(wrapperName)
        if existing ~= nil and not existing:IsA("Model") then
            error("character destination already contains a non-Model instance named " .. wrapperName)
        end
        if existing ~= nil and existing:GetAttribute("Game1CharacterRig") ~= true then
            error("refusing to replace an unmanaged Model named " .. wrapperName)
        end

        local wrapper = existing :: Model?
        if wrapper == nil then
            wrapper = Instance.new("Model")
            wrapper.Name = wrapperName
            wrapper.Parent = destination
        end

        local previousRig = wrapper:FindFirstChild("ImportedRig")
        if previousRig ~= nil then
            previousRig.Name = "ImportedRig_Previous"
        end
        importedRig.Name = "ImportedRig"
        importedRig.Parent = wrapper

        local hostOk, hostError = pcall(function()
            ensureCharacterHost(wrapper :: Model, importedRig)
        end)
        if not hostOk then
            importedRig:Destroy()
            if previousRig ~= nil then
                previousRig.Name = "ImportedRig"
            elseif existing == nil then
                wrapper:Destroy()
            end
            error(hostError)
        end
        if previousRig ~= nil then
            previousRig:Destroy()
        end

        local _, templateInfo = CharacterTemplate.EnsureCanonicalRoot(wrapper :: Model, importedRig)
        stats = modelRigStats(importedRig)

        wrapper:SetAttribute("Game1CharacterRig", true)
        wrapper:SetAttribute("Game1PlacementMode", "character-controller")
        wrapper:SetAttribute("Game1ModelAssetId", tostring(assetId))
        return wrapper :: Model, stats, templateInfo
    end

    local WEAPON_GRIP_NAME = "Game1WeaponGrip"

    local function weaponReferencePart(model: Model): BasePart?
        if model.PrimaryPart then
            return model.PrimaryPart
        end
        local parts = {}
        for _, descendant in model:GetDescendants() do
            if descendant:IsA("BasePart") then
                table.insert(parts, descendant)
            end
        end
        table.sort(parts, function(left, right)
            return left:GetFullName() < right:GetFullName()
        end)
        return parts[1]
    end

    local function ensureWeaponGrip(model: Model): Attachment
        local referencePart = weaponReferencePart(model)
        if not referencePart then
            error("weapon model contains no BasePart for grip reference")
        end

        for _, descendant in model:GetDescendants() do
            if descendant:IsA("Attachment") and descendant.Name == WEAPON_GRIP_NAME then
                descendant:Destroy()
            end
        end

        -- FBX/Model pivots are editor/runtime state and Model.WorldPivot is not
        -- replicated. Persist the actual grip point as an Attachment instead.
        -- Position comes from the imported model pivot; orientation is deliberately
        -- canonical world XYZ so two visually identical FBX weapons cannot equip
        -- differently only because their hidden Model pivot axes differ.
        local importedPivot = model:GetPivot()
        local canonicalGripWorld = CFrame.new(importedPivot.Position)
        local grip = Instance.new("Attachment")
        grip.Name = WEAPON_GRIP_NAME
        grip.CFrame = referencePart.CFrame:ToObjectSpace(canonicalGripWorld)
        grip:SetAttribute("Game1WeaponGrip", true)
        grip.Parent = referencePart
        model:SetAttribute("Game1WeaponGripMode", "attachment-v1")
        return grip
    end

    local function prepareWeaponModel(model: Model)
        for _, descendant in model:GetDescendants() do
            if descendant:IsA("Humanoid") or descendant:IsA("AnimationController") then
                descendant:Destroy()
            elseif descendant:IsA("BasePart") then
                descendant.Anchored = true
                descendant.CanCollide = false
                descendant.CanTouch = false
                descendant.CanQuery = false
                descendant.Massless = true
            end
        end
        ensureWeaponGrip(model)
    end

    -- Optional per-MeshPart authoring override: different meshes may reuse the
    -- same Image ID with independent Alpha transparency flags.
    local function explicitMeshAlpha(mesh: MeshPart, texture: any, meshAppearance: any): boolean
        local settings=if typeof(meshAppearance)=="table" then meshAppearance[mesh.Name] else nil
        if typeof(settings)=="table" and type(settings.alphaEnabled)=="boolean" then
            return settings.alphaEnabled
        end
        return texture.alphaEnabled==true
    end

    local function applyWeaponTextures(model: Model, textures: { any }, meshAppearance: any, skipOverrides: boolean?): any
        local meshParts = {}
        for _, descendant in model:GetDescendants() do
            if descendant:IsA("MeshPart") then
                table.insert(meshParts, descendant)
            end
        end
        table.sort(meshParts, function(left, right)
            return left:GetFullName() < right:GetFullName()
        end)

        local validTextures = {}
        for _, row in ipairs(textures or {}) do
            local assetId = tonumber(row.assetId)
            if assetId and assetId > 0 then
                table.insert(validTextures, {
                    slot = string.lower(tostring(row.slot or "")),
                    assetId = tostring(math.floor(assetId)),
                    alphaEnabled = row.alphaEnabled == true,
                })
            end
        end

        local function inherited(mesh: MeshPart): boolean
            return not skipOverrides or (meshAppearance[mesh.Name] == nil and string.lower(mesh.Name) ~= "rig_carrier")
        end
        local applied = 0
        local unmatched = 0
        if #validTextures == 1 then
            local uri = "rbxassetid://" .. validTextures[1].assetId
            for _, mesh in ipairs(meshParts) do
                if inherited(mesh) then
                    StudioTextureAppearance.Apply(mesh, uri, explicitMeshAlpha(mesh,validTextures[1],meshAppearance))
                    applied += 1
                end
            end
        elseif #validTextures > 1 then
            for index, texture in ipairs(validTextures) do
                local matched = false
                for _, mesh in ipairs(meshParts) do
                    local meshName = string.lower(mesh.Name)
                    if inherited(mesh) and texture.slot ~= "" and string.find(meshName, texture.slot, 1, true) then
                        StudioTextureAppearance.Apply(mesh, "rbxassetid://" .. texture.assetId, explicitMeshAlpha(mesh,texture,meshAppearance))
                        matched = true
                        applied += 1
                    end
                end
                if not matched and #validTextures == #meshParts and meshParts[index] and inherited(meshParts[index]) then
                    StudioTextureAppearance.Apply(meshParts[index], "rbxassetid://" .. texture.assetId, explicitMeshAlpha(meshParts[index],texture,meshAppearance))
                    matched = true
                    applied += 1
                end
                if not matched then
                    unmatched += 1
                end
            end
        end

        return {
            meshParts = #meshParts,
            textureAssets = #validTextures,
            applied = applied,
            unmatched = unmatched,
        }
    end

    -- Explicit monster appearance uses the same canonical binder as buildings.
    -- Resolve every authored mesh before touching the existing Studio template.
    local function applyMonsterAppearance(model: Model, textures: { any }, overrides: any): any
        local byName = {}
        local duplicate = {}
        for _, mesh in model:GetDescendants() do
            if mesh:IsA("MeshPart") then
                if byName[mesh.Name] then duplicate[mesh.Name] = true end
                byName[mesh.Name] = mesh
            end
        end
        local bySlot = {}
        for _, texture in ipairs(textures) do
            bySlot[texture.slot] = tostring(texture.assetId or "")
        end
        local plan = {}
        local visualOverrides = {}
        for name, settings in pairs(overrides) do
            local mesh = byName[name]
            if not mesh or duplicate[name] or string.lower(name) == "rig_carrier" then
                error("Monster appearance: missing or ambiguous imported MeshPart " .. name)
            end
            local uri = nil
            if settings.doubleSided ~= nil and type(settings.doubleSided) ~= "boolean" then
                error("Monster appearance: invalid DoubleSided for " .. name)
            end
            if settings.appearanceMode == "imported" then
                if type(settings.doubleSided) ~= "boolean" then
                    error("Monster appearance: missing DoubleSided for " .. name)
                end
            else
                visualOverrides[name] = settings
            end
            if settings.appearanceMode ~= "material" and settings.appearanceMode ~= "imported" then
                local id = bySlot[settings.textureSlot]
                if not id or not id:match("^[1-9]%d*$") then
                    error("Monster appearance: missing published texture for " .. name)
                end
                uri = "rbxassetid://" .. id
            end
            table.insert(plan, {mesh=mesh, settings=settings, uri=uri})
        end
        -- Legacy texture matching remains available for unconfigured parts.
        local inheritedTextures = {}
        for _, texture in ipairs(textures) do
            if texture.explicitOnly ~= true then
                table.insert(inheritedTextures, texture)
            end
        end
        local stats = applyWeaponTextures(model, inheritedTextures, visualOverrides, true)
        local sidedApplied = 0
        for _, item in ipairs(plan) do
            if item.settings.appearanceMode ~= "imported" then
                StudioTextureAppearance.ApplyVisual(item.mesh, item.settings, item.uri)
            end
            if type(item.settings.doubleSided) == "boolean" then
                item.mesh.DoubleSided = item.settings.doubleSided
                if item.mesh.DoubleSided ~= item.settings.doubleSided then
                    error("Monster appearance: DoubleSided not applied to " .. item.mesh.Name)
                end
                sidedApplied += 1
            end
        end
        stats.doubleSidedApplied = sidedApplied
        stats.appearanceApplied = #plan
        return stats
    end

    -- Reject incomplete imported NPC skeletons before replacing a working Studio template.
    -- Registration owns the expected names; the plugin never encodes NPC-specific bones.
    local function assertExpectedBones(importedRig: Model, expected: any)
        if typeof(expected) ~= "table" or #expected == 0 then
            return
        end
        local present = {}
        for _, object in importedRig:GetDescendants() do
            if object:IsA("Bone") then
                present[object.Name] = true
            end
        end
        local missing = {}
        for _, name in expected do
            if typeof(name) == "string" and name ~= "" and not present[name] then
                table.insert(missing, name)
            end
        end
        if #missing > 0 then
            table.sort(missing)
            error(("Roblox imported an incomplete skeleton: %d of %d bones missing (%s). "
                .. "Republish the NPC model with the updated bone-survival pipeline and sync again.")
                :format(#missing, #expected, table.concat(missing, ", ", 1, math.min(12, #missing))))
        end
    end

    local function uniqueActorChild(parent, name)
        if not parent then return nil end
        local found = nil
        for _, child in ipairs(parent:GetChildren()) do
            if child.Name == name then
                assert(found == nil, "M778 duplicate template path: " .. child:GetFullName())
                found = child
            end
        end
        return found
    end

    local function validateActorDestination(data)
        local metadata = data.metadata or {}
        local key = tostring(metadata.monsterSlug or "")
        local kind = tostring(metadata.entityKind or "monster")
        assert(kind == "npc" or kind == "monster", "invalid actor kind")
        assert(key:match("^[a-z0-9][a-z0-9_]*$"), "invalid actor key")
        local species = key:gsub("_%d%d+$", "")
        local model = if species == key then key .. "_01" else key
        assert(metadata.speciesSlug == species and metadata.modelSlug == model,
            "M778 actor naming contract differs; restart Control Center and update Studio Bridge")
        local folders = data.destinationFolders or {}
        assert(#folders == 3 and folders[1] == kind .. "s" and folders[2] == species
            and folders[3] == "model" and data.wrapperName == model, "M778 noncanonical actor destination")
        local repo = uniqueActorChild(ServerStorage, kind .. "s")
        local oldSpecies = uniqueActorChild(repo, key)
        local oldContainer = uniqueActorChild(oldSpecies, "model")
        if species ~= key or model ~= key then
            assert(not uniqueActorChild(oldContainer, key),
                "M778 old template exists; run Edit migration before Sync: " .. key)
        end
        local targetSpecies = uniqueActorChild(repo, species)
        local targetContainer = uniqueActorChild(targetSpecies, "model")
        local target = uniqueActorChild(targetContainer, model)
        if target then
            local managed = if kind == "npc" then "Game1NpcRig" else "Game1MonsterRig"
            local attr = if kind == "npc" then "NpcSlug" else "MonsterSlug"
            assert(target:IsA("Model") and target:GetAttribute(managed) == true and target:GetAttribute(attr) == key,
                "M778 target template ownership differs: " .. model)
        end
    end

    local function placeMonsterRig(importedRig: Model, destination: Instance, wrapperName: string, assetId: number, metadata: any): (Model, any, any, any)
        wrapperName = validSegment(wrapperName)
        local actorKind = if tostring(metadata.entityKind or "monster") == "npc" then "npc" else "monster"
        local managedAttribute = if actorKind == "npc" then "Game1NpcRig" else "Game1MonsterRig"
        local stats = validateCharacterRig(importedRig)
        assertExpectedBones(importedRig, metadata.expectedBones)
        local existing = destination:FindFirstChild(wrapperName)
        if existing ~= nil and not existing:IsA("Model") then
            error(actorKind .. " destination already contains a non-Model instance named " .. wrapperName)
        end
        if existing ~= nil and existing:GetAttribute(managedAttribute) ~= true then
            error("refusing to replace an unmanaged " .. actorKind .. " Model named " .. wrapperName)
        end

        -- Apply to the staging rig before any existing wrapper is modified.
        local textureStats
        if actorKind == "monster" and metadata.explicitMonsterAppearance == true then
            textureStats = applyMonsterAppearance(importedRig, metadata.textures or {}, metadata.meshAppearance)
        else
            textureStats = applyWeaponTextures(importedRig, metadata.textures or {}, metadata.meshAppearance)
        end

        if actorKind == "monster" then
            CharacterTemplate.NormalizeMonsterRoot(importedRig)
        end
        local rarityDonors = nil
        if actorKind == "monster" then
            rarityDonors=Instance.new("Folder")
            rarityDonors.Name="Game1RaritySurfaces"
            for _, id in ipairs(metadata.rarityAlphaAssetIds or {}) do
                assert(type(id)=="string" and id:match("^[1-9]%d*$"),"Invalid rarity alpha Image ID")
                local surface=Instance.new("SurfaceAppearance")
                surface.Name="Image"..id
                surface.ColorMap="rbxassetid://"..id
                surface.AlphaMode=Enum.AlphaMode.Transparency
                surface.Parent=rarityDonors
            end
        end

        local wrapper = existing :: Model?
        if wrapper == nil then
            wrapper = Instance.new("Model")
            wrapper.Name = wrapperName
            wrapper.Parent = destination
        end

        local previousRig = wrapper:FindFirstChild("ImportedRig")
        if previousRig ~= nil then
            previousRig.Name = "ImportedRig_Previous"
        end
        importedRig.Name = "ImportedRig"
        importedRig.Parent = wrapper

        local hostOk, hostError = pcall(function()
            ensureCharacterHost(wrapper :: Model, importedRig)
        end)
        if not hostOk then
            importedRig:Destroy()
            if previousRig ~= nil then
                previousRig.Name = "ImportedRig"
            elseif existing == nil then
                wrapper:Destroy()
            end
            error(hostError)
        end
        if previousRig ~= nil then
            previousRig:Destroy()
        end

        local _, templateInfo = CharacterTemplate.EnsureCanonicalRoot(wrapper :: Model, importedRig)
        stats = modelRigStats(importedRig)

        if rarityDonors then
            local priorDonors=wrapper:FindFirstChild("Game1RaritySurfaces")
            if priorDonors then priorDonors:Destroy() end
            textureStats.rarityAlphaDonors=#rarityDonors:GetChildren()
            if textureStats.rarityAlphaDonors>0 then rarityDonors.Parent=wrapper else rarityDonors:Destroy() end
        end
        wrapper:SetAttribute(managedAttribute, true)
        wrapper:SetAttribute("Game1PlacementMode", "monster-rig")
        wrapper:SetAttribute("Game1ModelAssetId", tostring(assetId))
        wrapper:SetAttribute(if actorKind == "npc" then "NpcSlug" else "MonsterSlug", tostring(metadata.monsterSlug or wrapperName))
        return wrapper :: Model, stats, templateInfo, textureStats
    end

    local function placeWeaponModel(imported: Model, destination: Instance, wrapperName: string, assetId: number, metadata: any): (Model, any)
        wrapperName = validSegment(wrapperName)
        local existing = destination:FindFirstChild(wrapperName)
        if existing ~= nil and (not existing:IsA("Model") or existing:GetAttribute("Game1WeaponTemplate") ~= true) then
            error("refusing to replace unmanaged weapon instance named " .. wrapperName)
        end
        if existing then
            existing:Destroy()
        end

        imported.Name = wrapperName
        prepareWeaponModel(imported)
        imported:SetAttribute("Game1WeaponTemplate", true)
        imported:SetAttribute("Game1ModelAssetId", tostring(assetId))
        imported:SetAttribute("WeaponSlug", tostring(metadata.weaponSlug or wrapperName))
        imported:SetAttribute("WeaponType", tostring(metadata.weaponType or ""))
        imported:SetAttribute("WeaponRarity", tostring(metadata.rarity or ""))
        imported.Parent = destination

        local textureStats = applyWeaponTextures(imported, metadata.textures or {}, metadata.meshAppearance)
        return imported, textureStats
    end

    local function postModelLoadResult(payload: any)
        HttpService:RequestAsync({
            Url = BRIDGE_URL .. "/model-load-result",
            Method = "POST",
            Headers = {
                ["X-Game1-Token"] = BRIDGE_TOKEN,
                ["Content-Type"] = "application/json",
            },
            Body = HttpService:JSONEncode(payload),
        })
    end

    local function handleModelLoad(data: any)
        local result = {
            command = "model-load",
            project = "game1",
            schemaVersion = 1,
            assetId = tostring(data.assetId or ""),
        }
        local createdFolders: {Folder} = {}
        local importedSession: Model? = nil
        local ok, operationError = xpcall(function()
            local placementMode = tostring(data.placementMode or "")
            local expectedSchema = if placementMode == "monster-rig" then 2 else 1
            if tostring(data.project or "") ~= "game1" or tonumber(data.schemaVersion) ~= expectedSchema then
                error("invalid game1 model load command; restart Control Center and update Studio Bridge")
            end
            result.schemaVersion = expectedSchema
            if placementMode ~= "character-controller" and placementMode ~= "weapon-pivot" and placementMode ~= "monster-rig" and placementMode ~= "real-estate-rig" then
                error("unsupported game1 model placement mode")
            end
            local assetId = tonumber(data.assetId)
            if assetId == nil or assetId <= 0 then
                error("model load requires a numeric Roblox Asset ID")
            end

            if placementMode == "monster-rig" then validateActorDestination(data) end
            local loaded: Instance? = nil
            local lastError = ""
            for _ = 1, 8 do
                local loadedOk, value = pcall(function()
                    return AssetService:LoadAssetAsync(assetId)
                end)
                if loadedOk and value ~= nil then
                    loaded = value
                    break
                end
                lastError = tostring(value)
                task.wait(2)
            end
            if loaded == nil then
                error("Roblox Model Asset ID " .. tostring(assetId) .. " could not be loaded: " .. lastError)
            end

            -- Same rule as the reference project: strip only the single transport
            -- wrapper returned by AssetService and preserve the uploaded FBX tree.
            local importedRig: Instance = loaded
            local transportChildren = loaded:GetChildren()
            if loaded:IsA("Model") and #transportChildren == 1 then
                importedRig = transportChildren[1]
                importedRig.Parent = nil
                loaded:Destroy()
            end

            local normalizedModel = canonicalRigModel(importedRig)
            importedSession = normalizedModel
            if placementMode == "monster-rig" then validateActorDestination(data) end
            local destination = modelLoadDestination(data.destinationFolders or {}, createdFolders)
            if placementMode == "real-estate-rig" then
                local metadata = data.metadata or {}
                local wrapper, estateStats
                if typeof(metadata.syncPart) == "string" and metadata.syncPart ~= "" then
                    wrapper, estateStats = StudioRealEstatePartSync.Place(
                        normalizedModel, destination, tostring(data.wrapperName or ""), assetId, metadata)
                else
                    wrapper, estateStats = StudioRealEstateModel.Place(
                        normalizedModel, destination, tostring(data.wrapperName or ""), assetId, metadata, AssetService)
                end
                result.destination = wrapper:GetFullName()
                result.wrapperName = wrapper.Name
                result.realEstateStats = estateStats
                result.importedCount = #wrapper:GetDescendants()
            elseif placementMode == "weapon-pivot" then
                local wrapper, textureStats = placeWeaponModel(
                    normalizedModel,
                    destination,
                    tostring(data.wrapperName or ""),
                    assetId,
                    data.metadata or {}
                )
                result.destination = wrapper:GetFullName()
                result.wrapperName = wrapper.Name
                local grip = wrapper:FindFirstChild(WEAPON_GRIP_NAME, true)
                result.weaponStats = {
                    baseParts = modelRigStats(wrapper).baseParts,
                    textures = textureStats,
                    gripAttachment = grip ~= nil and grip:IsA("Attachment"),
                    gripMode = tostring(wrapper:GetAttribute("Game1WeaponGripMode") or ""),
                }
                result.importedCount = #wrapper:GetDescendants()
            elseif placementMode == "monster-rig" then
                local wrapper, stats, templateInfo, textureStats = placeMonsterRig(
                    normalizedModel,
                    destination,
                    tostring(data.wrapperName or ""),
                    assetId,
                    data.metadata or {}
                )
                result.destination = wrapper:GetFullName()
                result.wrapperName = wrapper.Name
                result.rigStats = stats
                result.template = templateInfo
                result.monsterStats = {
                    textures = textureStats,
                    monsterSlug = tostring(wrapper:GetAttribute("MonsterSlug") or wrapper:GetAttribute("NpcSlug") or ""),
                }
                result.importedCount = #wrapper:GetDescendants()
            else
                local wrapper, stats, templateInfo = placeCharacterRig(
                    normalizedModel,
                    destination,
                    tostring(data.wrapperName or ""),
                    assetId
                )
                result.destination = wrapper:GetFullName()
                result.wrapperName = wrapper.Name
                result.rigStats = stats
                result.template = templateInfo
                result.importedCount = #wrapper:GetDescendants()
            end
        end, debug.traceback)

        if not ok then
            -- Do not leave misleading empty ServerStorage paths when an asset
            -- fails validation. Never delete folders that existed beforehand,
            -- folders containing data, or an existing managed template.
            for index = #createdFolders, 1, -1 do
                local folder = createdFolders[index]
                if folder.Parent ~= nil and #folder:GetChildren() == 0 then
                    folder:Destroy()
                end
            end
            if importedSession and importedSession.Parent == nil then
                importedSession:Destroy()
            end
            result.error = tostring(operationError)
        end
        local postOk, postError = pcall(postModelLoadResult, result)
        if not postOk then
            warn("[game1 plugin] failed to report model load result: " .. tostring(postError))
        end
    end


    return handleModelLoad
end
