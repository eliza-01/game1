-- M791: appearance only. One lazy job per saved profile, shared M762 cache.
-- No yield in the population/rig attachment path. Failure leaves source art intact.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Registry = require(script.Parent:WaitForChild("MonsterTintRegistry"))
local Cache = require(script.Parent:WaitForChild("MonsterEvolutionAtlasCache"))
local Runtime = {}
local profiles = Registry.profiles
local states = {}
local bindings = setmetatable({}, {__mode="k"})
local meshBindings = setmetatable({}, {__mode="k"})
local queue, draining = {}, false
local MAX_PROFILE_PENDING = 16
local holderRoot, holders, holderCount = nil, {}, 0
local ROOT_NAME = "Game1MonsterTintContent"

local function sourceId(mesh)
    local appearance = mesh:FindFirstChildOfClass("SurfaceAppearance")
    local content = if appearance then appearance.ColorMapContent else mesh.TextureContent
    if content.SourceType == Enum.ContentSourceType.None then return nil, appearance end
    assert(content.SourceType == Enum.ContentSourceType.Uri, "Non-URI source color atlas on "..mesh.Name)
    local uri = content.Uri
    local id = uri:match("^rbxassetid://(%d+)$") or uri:match("^https?://www%.roblox%.com/asset/%?id=(%d+)$")
    assert(id, "Unregistered color atlas on "..mesh.Name)
    return id, appearance
end

local function scan(visual, recipes)
    local writes, seen = {}, {}
    for _, mesh in ipairs(visual:GetDescendants()) do
        if mesh:IsA("MeshPart") then
            local id, appearance = sourceId(mesh)
            if id then
                local recipe = assert(recipes[id], "Unexpected color atlas #"..id.." on "..mesh.Name)
                seen[id] = true
                if recipe.adjusted then
                    -- Do not strip PBR or replace authored auxiliary maps with defaults.
                    assert(not appearance, "PBR tint requires native acceptance: "..mesh.Name)
                    table.insert(writes, {mesh=mesh, id=id, original=mesh.TextureContent})
                end
            end
        end
    end
    for id in pairs(recipes) do assert(seen[id], "Missing color atlas #"..id) end
    return writes
end

local function recipesOf(profile, definition)
    assert(definition.status=="PUBLISHED" and tostring(definition.modelAssetId)==profile.modelAssetId,
        "Base model changed; refresh Tint Lab and Rojo")
    local recipes = {}
    for slot, recipe in pairs(profile.atlases) do
        local source = definition.textures[slot]
        assert(source and tostring(source.assetId)==recipe.source.assetId and source.sha256==recipe.source.sha256,
            "Base atlas changed: "..slot)
        recipes[recipe.source.assetId] = recipe
    end
    for slot in pairs(definition.textures) do assert(profile.atlases[slot], "Missing recipe slot: "..slot) end
    return recipes
end

local function warnOnce(state, reason)
    reason = tostring(reason):sub(1,240)
    if not state.reported[reason] then
        state.reported[reason] = true
        warn("[M791][monster-tint] "..state.profile.variantId.." · FALLBACK · "..reason)
    end
    return reason
end

local function mark(model, status, reason)
    model:SetAttribute("MonsterTintState",status)
    model:SetAttribute("MonsterTintError",reason)
end

local function apply(model, visual, state)
    if not model.Parent then return end
    if state.status ~= "READY" then
        mark(model,state.status,state.error)
        return
    end
    if not visual then -- shell only; LOD can use the prepared shared atlas
        mark(model,"READY",nil)
        return
    end
    if visual.Parent ~= model then return end
    local applied = {}
    local ok, err = pcall(function()
        for _, item in ipairs(scan(visual,state.recipes)) do
            local content = assert(state.contents[item.id], "Missing prepared atlas #"..item.id)
            -- Record before writing so even a failed postcondition is reversible.
            table.insert(applied,item)
            item.mesh.TextureContent = content
            assert(item.mesh.TextureContent.SourceType==content.SourceType,"Tint texture assignment rejected")
        end
    end)
    if not ok then
        for i=#applied,1,-1 do
            local item=applied[i]
            local restored, restoreError=pcall(function() item.mesh.TextureContent=item.original end)
            if not restored then warn("[M791][monster-tint] restore failed: "..tostring(restoreError)) end
        end
        mark(model,"FALLBACK",warnOnce(state,err))
    else
        mark(model,"READY",nil)
    end
end

local function sharedHolder(content, key)
    if holders[key] then return holders[key] end
    if not holderRoot then
        assert(not ReplicatedStorage:FindFirstChild(ROOT_NAME), "Tint holder name conflict")
        holderRoot=Instance.new("Folder")
        holderRoot.Name=ROOT_NAME
        holderRoot.Parent=ReplicatedStorage
    end
    holderCount += 1
    local holder=Instance.new("MeshPart")
    local ok,err=pcall(function()
        holder.Name="Atlas"..holderCount
        holder.Anchored=true; holder.CanCollide=false; holder.CanTouch=false; holder.CanQuery=false
        holder.Transparency=1; holder.CastShadow=false
        holder.TextureContent=content
        assert(holder.TextureContent.SourceType==content.SourceType,"Tint holder rejected")
        holder.Parent=holderRoot
    end)
    if not ok then holder:Destroy(); error(err,0) end
    holders[key]=holder.Name
    return holder.Name
end

local function build(state)
    local template, profile=state.template,state.profile
    assert(tostring(template:GetAttribute("Game1ModelAssetId"))==profile.modelAssetId,"Studio template Model ID differs")
    local visual=template:FindFirstChild("ImportedRig") or template
    scan(visual,state.recipes) -- fail before any expensive bake, including unsupported PBR
    local contents, mapping = {}, {}
    for id, recipe in pairs(state.recipes) do
        if recipe.adjusted then
            local content, key
            if profile.processorVersion=="physical-atlas" then
                local replacement=recipe.replacementAssetId
                assert(type(replacement)=="string" and replacement:match("^[1-9]%d*$"), "Invalid rarity atlas ID")
                content=Content.fromUri("rbxassetid://"..replacement)
                key="physical:"..replacement
            else
                local reason
                content, reason, key = Cache.Prepare(recipe.source,profile.processorVersion,recipe.parameters)
                assert(content,reason)
            end
            contents[id]=content
            mapping[id]=sharedHolder(content,key)
        end
    end
    local group=Instance.new("Folder")
    group.Name=profile.variantId
    for id, name in pairs(mapping) do group:SetAttribute("A"..id,name) end
    group.Parent=holderRoot -- publish only after every adjusted slot is prepared
    return contents
end

local function drain()
    while #queue>0 do
        local state=table.remove(queue,1)
        local ok, result=pcall(build,state)
        if ok then
            state.contents=result; state.status="READY"
            print("[M791][monster-tint] "..state.profile.variantId.." · READY · r"..state.profile.revision)
        else
            state.status="FALLBACK"; state.error=warnOnce(state,result)
        end
        state.template=nil
        for model in pairs(state.waiters) do
            if bindings[model]==state and model.Parent then
                -- Resolve the CURRENT rig. Never retain a released visual across a yield.
                apply(model,model:FindFirstChild("ImportedRig"),state)
            end
        end
        table.clear(state.waiters)
    end
    draining=false
end

-- Explicit per-rarity overrides take precedence over the atlas processor.
-- Only cloned visual meshes are edited; missing entries retain the base rig.
local function applyMeshProfile(model, visual, state)
    if not model.Parent then return end
    if not visual then
        if state.profile.review and state.profile.review~="" then mark(model,"FALLBACK",state.profile.review) else mark(model,"MESH",nil) end
        return
    end
    if visual.Parent ~= model then return end
    local byName, duplicate = {}, {}
    for _, mesh in ipairs(visual:GetDescendants()) do
        if mesh:IsA("MeshPart") and string.lower(mesh.Name) ~= "rig_carrier" then
            if byName[mesh.Name] then duplicate[mesh.Name]=true end
            byName[mesh.Name]=mesh
        end
    end
    local failures={}
    if state.profile.review and state.profile.review~="" then table.insert(failures,state.profile.review) end
    for name, opts in pairs(state.profile.meshes) do
        local mesh=byName[name]
        if not mesh or duplicate[name] then
            table.insert(failures,name..": missing or ambiguous mesh")
        else
            local original={material=mesh.Material,color=mesh.Color,texture=mesh.TextureID,sided=mesh.DoubleSided}
            local detached,created={},nil
            local ok,reason=pcall(function()
                if opts.appearanceMode~="imported" then
                    local atlas=opts.appearanceMode=="atlas" or opts.appearanceMode=="material_atlas"
                    local material=assert(Enum.Material[opts.visualMaterial],"Unsupported material")
                    assert(material~=Enum.Material.Air and material~=Enum.Material.Water,"Invalid mesh material")
                    local color=Color3.fromHex(opts.visualColor)
                    local uri=atlas and ("rbxassetid://"..assert(opts.assetId)) or ""
                    if atlas and opts.alphaEnabled then
                        -- ColorMap is PluginSecurity. Use a Studio-synced native donor rather
                        -- than an EditableImage or a protected runtime write.
                        local donors=state.template:FindFirstChild("Game1RaritySurfaces")
                        local donor=donors and donors:FindFirstChild("Image"..opts.assetId)
                        if donor and donor:IsA("SurfaceAppearance") then
                            created=donor:Clone()
                        else
                            local id,surface=sourceId(mesh)
                            assert(surface and id==opts.assetId and surface.AlphaMode==Enum.AlphaMode.Transparency,
                                "Alpha atlas requires Sync Studio")
                            created=surface:Clone()
                        end
                        created.Color=color
                    end
                    for _, child in ipairs(mesh:GetChildren()) do
                        if child:IsA("SurfaceAppearance") then table.insert(detached,child);child.Parent=nil end
                    end
                    mesh.Material=material
                    mesh.Color=color
                    mesh.TextureID=uri
                    if created then created.Parent=mesh end
                end
                if type(opts.doubleSided)=="boolean" then mesh.DoubleSided=opts.doubleSided end
            end)
            if ok then
                for _, child in ipairs(detached) do child:Destroy() end
            else
                if created then created:Destroy() end
                pcall(function()mesh.Material=original.material;mesh.Color=original.color;mesh.TextureID=original.texture end)
                pcall(function()mesh.DoubleSided=original.sided end)
                for _, child in ipairs(detached) do child.Parent=mesh end
                table.insert(failures,name..": "..tostring(reason))
            end
        end
    end
    if #failures>0 then
        local reason=table.concat(failures,"; "):sub(1,240)
        mark(model,"FALLBACK",reason)
        if not state.reported then state.reported=true;warn("[monster-rarity-mesh] "..reason) end
    else
        mark(model,"MESH",nil)
    end
end

local function register(model, visual, definition, template)
    local tier=model:GetAttribute("MonsterRarity") or "common"
    local explicit=Registry.meshProfiles and Registry.meshProfiles[definition.slug]
    explicit=explicit and explicit[tier]
    model:SetAttribute("MonsterTintProfile",nil)
    if explicit then
        assert(definition.status=="PUBLISHED" and tostring(definition.modelAssetId)==explicit.modelAssetId
            and tostring(template:GetAttribute("Game1ModelAssetId"))==explicit.modelAssetId,"Rarity mesh base model changed")
        local state={profile=explicit,template=template}
        -- LOD1 is a single merged mesh. Only one-mesh profiles can be mapped
        -- without inventing UVs or flattening independent materials.
        if explicit.meshCount==1 then
            local name,opts=next(explicit.meshes)
            if name and opts.appearanceMode~="imported" and not opts.alphaEnabled then
                local baseVisual=template:FindFirstChild("ImportedRig") or template
                local source=baseVisual:FindFirstChild(name,true)
                if source and source:IsA("MeshPart") then
                    local ok,id=pcall(sourceId,source)
                    if opts.appearanceMode=="material" or (ok and id) then
                        model:SetAttribute("MonsterMeshLodMaterial",opts.visualMaterial)
                        model:SetAttribute("MonsterMeshLodColor",opts.visualColor)
                        model:SetAttribute("MonsterMeshLodSource",opts.appearanceMode=="material" and "" or id)
                        model:SetAttribute("MonsterMeshLodAtlas",opts.assetId or "")
                    end
                end
            end
        end
        meshBindings[model]=state
        applyMeshProfile(model,visual,state)
        return
    end
    local atlasMode=Registry.modes and Registry.modes[definition.slug]=="atlas"
    local family
    if atlasMode then
        family=Registry.atlasProfiles and Registry.atlasProfiles[definition.slug]
    else
        family=profiles[definition.slug]
    end
    local profile=family and family[tier]
    model:SetAttribute("MonsterTintProfile",nil)
    if not profile then
        if atlasMode then mark(model,"SOURCE",nil)
        elseif tier~="common" then mark(model,"FALLBACK","No current saved profile: "..tier) end
        return
    end
    model:SetAttribute("MonsterTintProfile",profile.variantId)
    local valid, recipes=pcall(recipesOf,profile,definition)
    if not valid then
        mark(model,"FALLBACK",tostring(recipes))
        return
    end
    -- Gameplay tier is read-only here, including missing/OFF/failed profiles.
    if not profile.enabled then mark(model,"OFF",nil); return end
    local adjusted=false
    for _, recipe in pairs(recipes) do if recipe.adjusted then adjusted=true; break end end
    if not adjusted then mark(model,"SOURCE",nil); return end
    local state=states[profile.variantId]
    if not state then
        state={profile=profile,recipes=recipes,template=template,status="PENDING",
            waiters=setmetatable({}, {__mode="k"}),reported={}}
        states[profile.variantId]=state
        if atlasMode then
            -- URI atlas preparation is synchronous and must not consume the pixel-bake queue.
            local ok, result=pcall(build,state)
            if ok then state.contents=result; state.status="READY"
            else state.status="FALLBACK"; state.error=warnOnce(state,result) end
            state.template=nil
        elseif #queue>=MAX_PROFILE_PENDING then
            state.status="FALLBACK"; state.error=warnOnce(state,"Profile queue budget exceeded")
            state.template=nil
        else
            table.insert(queue,state)
            if not draining then draining=true; task.defer(drain) end
        end
    end
    bindings[model]=state
    if state.status=="PENDING" then state.waiters[model]=true end
    apply(model,visual,state)
end

local function guarded(model, action, ...)
    local ok, err=pcall(action,model,...)
    if not ok then
        bindings[model]=nil
        meshBindings[model]=nil
        mark(model,"FALLBACK",tostring(err):sub(1,240))
        warn("[M791][monster-tint] appearance failed: "..tostring(err))
    end
end
function Runtime.Register(model, visual, definition, template)
    guarded(model,register,visual,definition,template)
end
local function attach(model, visual)
    local meshState=meshBindings[model]
    if meshState then applyMeshProfile(model,visual,meshState);return end
    local state=bindings[model]
    if state then apply(model,visual,state) end
end
function Runtime.Attach(model, visual)
    guarded(model,attach,visual)
end

return table.freeze(Runtime)
