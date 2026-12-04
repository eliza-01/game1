return function(RunService, Workspace, ChangeHistoryService, FIRE_WORLD_UP, FIRE_ANCHOR)
-- M713: authored native Block Fire. The ParticleEmitter is the saved visual;
-- attributes are editor-only profile controls, not a second runtime renderer.
local Block = {}
do
    local anchorName = "Game1FireDirectionBlock"
    local flag = "Game1BlockFire"
    local prefix = "BlockFire_"
    local textureName = "fx__fire__torch__block__01"
    local Profile = __GAME1_BLOCK_PROFILE__
    local assetKey = Profile.textureKey
    Block.fields = Profile.fields
    Block.stages = Profile.stages
    Block.normalize = Profile.normalize
    function Block.loadGameplay(mode)
        return Profile.load(Workspace,game:GetService("HttpService"),mode)
    end
    function Block.saveGameplay(mode, settings)
        assert(RunService:IsEdit(), "Edit Mode only")
        local key = Profile.key(mode)
        local value = game:GetService("HttpService"):JSONEncode(Profile.serialize(settings))
        local recording = assert(ChangeHistoryService:TryBeginRecording("Save gameplay fire profile"),"Finish active Studio edit first")
        Workspace:SetAttribute(key,value)
        ChangeHistoryService:FinishRecording(recording,Enum.FinishRecordingOperation.Commit)
    end
    function Block.value(emitter,key)
        return emitter:GetAttribute(prefix .. key)
    end
    function Block.read(emitter)
        local values = {}
        for _, field in ipairs(Block.fields) do values[field[1]] = emitter:GetAttribute(prefix .. field[1]) end
        for _, stage in ipairs(Block.stages) do
            local key = "Color" .. stage[1]
            values[key] = emitter:GetAttribute(prefix .. key)
        end
        return Block.normalize(values)
    end
    function Block.capture(emitter)
        return {settings = Profile.serialize(Block.read(emitter)), enabled = emitter.Enabled}
    end
    function Block.align(bone, anchor)
        local offset = anchor:GetAttribute("Game1FireOffset")
        if typeof(offset) ~= "Vector3" then offset = Vector3.zero end
        local frame = if bone:IsA("Bone") then bone.TransformedWorldCFrame else bone.CFrame
        local desired = frame.Rotation:Inverse() * CFrame.new(offset)
        if anchor.CFrame ~= desired then anchor.CFrame = desired end
    end
    function Block.apply(emitter, bone, anchor, settings)
        anchor:SetAttribute("Game1FireOffset", Profile.apply(emitter,settings,true))
        Block.align(bone, anchor)
    end
    function Block.find(bone)
        local found, count, anchors = nil, 0, 0
        for _, anchor in ipairs(bone:GetChildren()) do
            if anchor.ClassName == "Attachment" and anchor.Name == anchorName then
                anchors += 1
                for _, obj in ipairs(anchor:GetChildren()) do
                    if obj:IsA("ParticleEmitter") and obj:GetAttribute(flag) == true then
                        count += 1
                        found = obj
                    end
                end
            end
        end
        return found,count,anchors
    end
    function Block.legacy(bone)
        local found = {}
        for _, obj in ipairs(bone:GetChildren()) do
            if obj:IsA("Fire") then table.insert(found,obj)
            elseif obj.ClassName == "Attachment" then
                for _, effect in ipairs(obj:GetChildren()) do
                    if effect:IsA("Fire") then table.insert(found,effect) end
                end
            end
        end
        return found
    end
    function Block.gameplay(bone)
        return bone:IsA("Bone") and (bone.Name == "fire_socket" or bone.Name == "fireplace_01_socket")
    end
    local normalizedTexture = Profile.texture
    function Block.texture()
        return normalizedTexture(Workspace:GetAttribute(assetKey)) or Profile.defaultTexture
    end
    function Block.saveTexture(value)
        local texture = normalizedTexture(value)
        if not texture or not RunService:IsEdit() then return nil end
        Workspace:SetAttribute(assetKey,texture)
        return texture
    end
    -- Explicit one-time native publication of the exact approved 32x32 alpha
    -- mask. No automatic uploads or retries. Existing Image ID is reusable.
    function Block.publishTexture()
        if Block.texture() ~= "" then return Block.texture() end
        assert(RunService:IsEdit() and game.CreatorId > 0, "Open the creator-owned published Place, or enter an existing Image Asset ID.")
        local assetService = game:GetService("AssetService")
        local image = assert(assetService:CreateEditableImage({Size = Vector2.new(32,32)}), "EditableImage unavailable")
        local ok, result, id = pcall(function()
            local alpha = "000000000200000000000000000000000000000000000000000000010000000000000002000e10101010101010101010101010101010101010101000010100000000040066ecedeff0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0edef990003010000020065ffffffffffffffffffffffffffffffffffffffffffffffff9a000001030166fffcfdfefefefefefefefefefefefefefefefefefefefefefaff9b0703000ff7fefdfffffffffffffffffffffffffffffffffffffffffffffffbff3e000010effffefffffffffffffffffffffffffffffffffffffffffffffffdfd41000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010f0fffefffffffffffffffffffffffffffffffffffffffffffffffdff40000010eefffefffffffffffffffffffffffffffffffffffffffffffffffdfd3f000011fbfdfefffffffffffffffffffffffffffffffffffffffffffffffbff430003049afffafffffffffffffffffffffffffffffffffffffffffffffbffca14020101009afffbfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfbffca110001000103009bffffffffffffffffffffffffffffffffffffffffffffca1200020000000101003d404040404040404040404040404040404040403f400d000200000000000001000000000000000000000000000000000000000000000001000000"
            local pixels = buffer.create(4096)
            for i = 0,1023 do
                buffer.writeu8(pixels,i*4,255)
                buffer.writeu8(pixels,i*4+1,255)
                buffer.writeu8(pixels,i*4+2,255)
                buffer.writeu8(pixels,i*4+3,tonumber(alpha:sub(i*2+1,i*2+2),16))
            end
            image:WritePixelsBuffer(Vector2.zero,Vector2.new(32,32),pixels)
            return assetService:CreateAssetAsync(image,Enum.AssetType.Image,{
                Name = textureName, Description = "Eyesland decorative torch particle",
                CreatorId = game.CreatorId,
                CreatorType = if game.CreatorType == Enum.CreatorType.Group then Enum.AssetCreatorType.Group else Enum.AssetCreatorType.User,
            })
        end)
        image:Destroy()
        assert(ok, tostring(result))
        assert(result == Enum.CreateAssetResult.Success and tonumber(id), tostring(id))
        -- Persist the returned ID even if the image is still in moderation.
        local texture = assert(Block.saveTexture(tostring(id)),"Invalid published image ID")
        print("[M713] Published " .. textureName .. " · " .. texture .. " · save the Place")
        return texture
    end
    function Block.stage(bone, settings, texture, enabled)
        local anchor = Instance.new("Attachment")
        anchor.Name = anchorName
        anchor:SetAttribute(FIRE_WORLD_UP,true)
        local emitter = Instance.new("ParticleEmitter")
        emitter.Name = "Game1BlockFire"
        emitter.Enabled = false
        Profile.configure(emitter,texture)
        emitter.Parent = anchor
        local ok, reason = pcall(Block.apply,emitter,bone,anchor,settings)
        if not ok then anchor:Destroy(); error(reason,0) end
        return {bone=bone, anchor=anchor, emitter=emitter, enabled=enabled}
    end
    function Block.previewAnchors(bone)
        local previews = {}
        for _, name in ipairs({"TorchBlockPreview","TorchFlipbookPreview"}) do
            local obj = bone:FindFirstChild(name)
            if obj and obj.ClassName == "Attachment" and #obj:GetChildren() == 1 then
                local child = obj:FindFirstChild("Flame")
                if child and child:IsA("ParticleEmitter") then table.insert(previews,obj) end
            end
        end
        return previews
    end
    -- Explicit creation on one selected Bone or Part; never recreate a saved emitter.
    -- Studio owns asset fetching, just as for other authored native effects.
    function Block.create(bone, settings, enabled)
        assert(RunService:IsEdit() and (bone:IsA("Bone") or bone:IsA("BasePart"))
            and bone:IsDescendantOf(Workspace), "Choose a Bone or Part in Edit Mode")
        local existing, count, anchors = Block.find(bone)
        assert(count <= 1 and anchors == count, "Duplicate or incomplete Block Fire on one Bone / Part: resolve manually")
        if existing then
            if settings then Block.apply(existing,bone,existing.Parent,settings) end
            if enabled ~= nil then existing.Enabled = enabled end
            return existing
        end
        local texture = assert(normalizedTexture(Block.texture()), "Enter a published Image Asset ID first (no rbxtemp).")
        local old = Block.legacy(bone)
        assert(#old <= 1, "Multiple legacy Fires on one Bone / Part: resolve manually")
        local previews = Block.previewAnchors(bone)
        if enabled == nil then
            enabled = if #previews > 0 then previews[1].Flame.Enabled elseif old[1] then old[1].Enabled else true
        end
        if not settings and Block.gameplay(bone) then
            settings = Block.loadGameplay(if bone.Name == "fireplace_01_socket" then "fireplace" else "campfire")
        end
        local plan = Block.stage(bone,settings,texture,enabled)
        local recording = ChangeHistoryService:TryBeginRecording("Create Fire")
        if not recording then
            plan.anchor:Destroy()
            error("Finish the active Studio edit before creating Fire",0)
        end
        local ok, reason = pcall(function()
            plan.anchor.Parent = bone
            plan.emitter.Enabled = enabled
        end)
        if not ok then
            plan.anchor:Destroy()
            ChangeHistoryService:FinishRecording(recording,Enum.FinishRecordingOperation.Cancel)
            error(reason,0)
        end
        -- One visual per socket. Only the explicitly selected Bone or Part is affected.
        -- No mass migration, no cloud preflight gate; Studio Undo restores the prior visual.
        local committed, commitError = pcall(function()
            for _, fire in ipairs(old) do
                local parent = fire.Parent
                fire:Destroy()
                if parent and parent.ClassName == "Attachment" and parent.Name:sub(1,#FIRE_ANCHOR) == FIRE_ANCHOR and #parent:GetChildren() == 0 then parent:Destroy() end
            end
            for _, preview in ipairs(previews) do preview:Destroy() end
        end)
        ChangeHistoryService:FinishRecording(recording,Enum.FinishRecordingOperation.Commit)
        if not committed then error("Creation interrupted; use Studio Undo: " .. tostring(commitError),0) end
        return plan.emitter
    end
end
return Block
end
