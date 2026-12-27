-- Visual-only projection of authoritative Wood stacks. Native rigid equipment
-- attachment to the animated pelvis; no physics contacts, remotes or frame work.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local InsertService=game:GetService("InsertService")
local AssetService=game:GetService("AssetService")
local Shared=RS:WaitForChild("Game1Shared")
local World=Shared:WaitForChild("world")
local Registry=require(World:WaitForChild("LocationAssetRegistry"))
local Appearance=require(World:WaitForChild("RuntimeVisualAppearance"))
local Profile=require(Shared:WaitForChild("gathering"):WaitForChild("WoodCarryProfile"))
local Layout=require(Shared:WaitForChild("gathering"):WaitForChild("WoodCarryLayout"))
local Gathering=require(Shared:WaitForChild("gathering"):WaitForChild("GatheringProfile"))
local Service={}
local owners={}
local prototype,loading=nil,false
local retryAt=0
local rotation=CFrame.Angles(math.rad(Profile.RotationX),math.rad(Profile.RotationY),math.rad(Profile.RotationZ))
local function clear(state)
    if state.model then state.model:Destroy() end
    state.model,state.pelvis,state.frame,state.parts=nil,nil,nil,nil
end
local function pelvisFor(character)
    local visual=character:FindFirstChild("Visual") or character
    local carrier=visual:FindFirstChild("rig_carrier",true)
    local pelvis=carrier and carrier:FindFirstChild("pelvis",true)
    return pelvis and pelvis:IsA("Bone") and pelvis or nil
end
local function cloneLog()
    local part=prototype:Clone()
    part.Anchored=false;part.Massless=true;part.RootPriority=-127
    part.CanCollide=false;part.CanTouch=false;part.CanQuery=false
    return part
end
local function extent(axis,size)
    return math.abs(axis.X)*size.X+math.abs(axis.Y)*size.Y+math.abs(axis.Z)*size.Z
end
local function refresh(player,state)
    local character=state.character
    if not character or player.Character~=character or character:GetAttribute("EquippedWeaponType")~=Gathering.RequiredTool then
        clear(state);return
    end
    local pelvis=pelvisFor(character)
    local root=character and character.PrimaryPart
    if not prototype or not pelvis or not root or state.count==0 then clear(state);return end
    if state.pelvis~=pelvis or not state.model or state.model.Parent~=character then
        clear(state)
        local model=Instance.new("Model")
        model.Name="WoodCarry"
        model:SetAttribute("Game1RigidEquipment",true)
        state.model,state.pelvis,state.parts=model,pelvis,{}
        -- Convert the character's upright facing basis to the authored pelvis
        -- rest frame once. The native constraint subsequently follows animation.
        local rest=pelvis.WorldCFrame
        state.frame=rest:ToObjectSpace(CFrame.new(rest.Position)*root.CFrame.Rotation)
        model.Parent=character
    end
    if #state.parts==state.count then return end
    local size=prototype.Size
    local inverse=rotation:Inverse()
    local height=extent(inverse.UpVector,size)
    local depth=extent(inverse.LookVector,size)
    local parts=state.parts
    for i=#parts,state.count+1,-1 do parts[i]:Destroy();parts[i]=nil end
    for i=#parts+1,state.count do
        local x,y,z=Layout.Offset(i,height,depth,Profile)
        local offset=state.frame*CFrame.new(x,y,z)*rotation
        local part=cloneLog()
        part.Name="Log_"..i
        part.CFrame=pelvis.TransformedWorldCFrame*offset
        if i==1 then
            local grip=Instance.new("Attachment")
            grip.Name="Game1WoodCarryGrip";grip.CFrame=offset:Inverse();grip.Parent=part
            local joint=Instance.new("RigidConstraint")
            joint.Name="Game1RigidEquipmentJoint";joint.Attachment0=pelvis; joint.Attachment1=grip; joint.Parent=part
        else
            -- Use a stable relative frame even if the native root is one pose
            -- behind. Never weld to the character's physical collider.
            local rx,ry,rz=Layout.Offset(1,height,depth,Profile)
            local first=state.frame*CFrame.new(rx,ry,rz)*rotation
            part.CFrame=parts[1].CFrame*first:ToObjectSpace(offset)
            local weld=Instance.new("WeldConstraint")
            weld.Name="Game1RigidEquipmentPiece";weld.Part0=parts[1];weld.Part1=part;weld.Parent=part
        end
        part.Parent=state.model;parts[i]=part
        if i==1 then state.model.PrimaryPart=part end
    end
end
local function safeRefresh(player,state)
    local ok,err=pcall(refresh,player,state)
    if not ok then clear(state);warn("[game1][wood-carry] mount failed: "..tostring(err)) end
end
local function acquire()
    if prototype or loading or os.clock()<retryAt then return end
    loading=true
    task.spawn(function()
        local wrapper
        local ok,result=pcall(function()
            local row=assert(Registry.assets[Profile.AssetSlug],"firewood_02 missing")
            local id=assert(tonumber(row.modelAssetId),"wood carry asset not published")
            local loaded,value=pcall(InsertService.LoadAsset,InsertService,id)
            if not loaded or not value then value=AssetService:LoadAssetAsync(id) end
            wrapper=value
            local mesh
            -- firewood_02 is a registered single-mesh publication. Importers
            -- may rename that mesh; reject multi-mesh publications rather than guess.
            for _,candidate in ipairs(wrapper:GetDescendants()) do
                if candidate:IsA("MeshPart") then
                    assert(not mesh,"multiple firewood meshes");mesh=candidate
                end
            end
            assert(mesh,"published firewood mesh missing")
            local copy=mesh:Clone()
            for _,d in ipairs(copy:GetDescendants()) do if not d:IsA("SurfaceAppearance") then d:Destroy() end end
            local spec=row.meshOptions.firewood
            if not Appearance.Apply(copy,{mode=spec.appearanceMode,material=spec.visualMaterial,color=spec.visualColor,textureId=spec.texture_asset_id,alpha=false}) then
                copy:Destroy();error("firewood appearance unavailable")
            end
            copy.Archivable=true
            return copy
        end)
        if wrapper then wrapper:Destroy() end
        loading=false
        if not ok then retryAt=os.clock()+15;warn("[game1][wood-carry] asset load failed: "..tostring(result));return end
        prototype=result
        for player,state in pairs(owners) do safeRefresh(player,state) end
    end)
end
local function unbindCharacter(state)
    if state.equipmentConnection then state.equipmentConnection:Disconnect() end
    state.equipmentConnection,state.character=nil,nil
    clear(state)
end
local function bindCharacter(player,state,character)
    unbindCharacter(state)
    if not character then return end
    state.character=character
    state.equipmentConnection=character:GetAttributeChangedSignal("EquippedWeaponType"):Connect(function()
        if owners[player]==state and state.character==character then
            safeRefresh(player,state)
            if character:GetAttribute("EquippedWeaponType")==Gathering.RequiredTool then acquire() end
        end
    end)
    safeRefresh(player,state)
end
local function removeOwner(player)
    local state=owners[player]
    if not state then return end
    owners[player]=nil
    state.added:Disconnect();state.removing:Disconnect()
    unbindCharacter(state)
end
function Service.Start()
    Players.PlayerRemoving:Connect(removeOwner)
    acquire()
end
function Service.SetCount(player,quantity)
    local count=Layout.Count(quantity,Profile)
    if count==0 then removeOwner(player);return end
    local state=owners[player]
    if not state then
        state={count=count};owners[player]=state
        state.added=player.CharacterAdded:Connect(function(character)
            -- CharacterService assembles the canonical rig before assigning Character.
            if owners[player]==state then bindCharacter(player,state,character) end
        end)
        state.removing=player.CharacterRemoving:Connect(function(character)
            if owners[player]==state and state.character==character then unbindCharacter(state) end
        end)
        bindCharacter(player,state,player.Character)
    else
        state.count=count
        safeRefresh(player,state)
    end
    if state.character and state.character:GetAttribute("EquippedWeaponType")==Gathering.RequiredTool then acquire() end
end
return table.freeze(Service)
