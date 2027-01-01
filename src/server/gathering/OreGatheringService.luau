-- Authored tagged whole deposits; exact queryable authored rock parts only.
-- Server validated melee checkpoint, one accepted grant per session.
local Players=game:GetService("Players")
local CS=game:GetService("CollectionService")
local RS=game:GetService("ReplicatedStorage")
local Shared=RS:WaitForChild("Game1Shared")
local World=Shared:WaitForChild("world")
local Profile=require(Shared:WaitForChild("gathering"):WaitForChild("OreProfile"))
local Catalog=require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Arc=require(Shared:WaitForChild("combat"):WaitForChild("MeleeArcGeometry"))
local Grid=require(World:WaitForChild("SpatialEnvelopeGrid"))
local Geometry=require(World:WaitForChild("SocketVolumeGeometry"))
local Inventory=require(script.Parent.Parent.inventory:WaitForChild("ItemInventoryService"))
local Query=require(script.Parent.Parent.combat:WaitForChild("MeleeTargetQuery"))
local Sway=require(script.Parent.Parent.world:WaitForChild("LandscapeSwayService"))
local Audio=require(script.Parent.Parent.audio:WaitForChild("CombatContactEvents"))
local State=require(script.Parent:WaitForChild("GatheringState"))
local Service={}
local index=Grid.new(24)
local models={}
local normalItemId,crystalItemId
local random=Random.new()
local started=false
local function track(node)
    for _,entry in ipairs(node.entries) do index:SetBounds(entry,Geometry.BoundsXZ(entry.part.CFrame,entry.part.Size)) end
end
local function restore(node)
    if not node.hidden then return end
    for part,flags in pairs(node.hidden) do
        if part.Parent then
            part.Transparency=flags[1];part.CanCollide=flags[2];part.CanTouch=flags[3];part.CanQuery=flags[4]
        end
    end
    node.hidden=nil
end
local function remove(model)
    local node=models[model];if not node then return end
    for _,entry in ipairs(node.entries) do index:Remove(entry) end
    if node.timer then task.cancel(node.timer) end
    restore(node)
    for _,connection in ipairs(node.connections) do connection:Disconnect() end
    model:SetAttribute("Game1GatheringHP",nil);model:SetAttribute("Game1GatheringMaxHP",nil);model:SetAttribute("Game1GatheringDepleted",nil)
    models[model]=nil
end
local function observe(model)
    if not model:IsA("Model") or not model:IsDescendantOf(workspace) or model:GetAttribute(Profile.DepositTag)~=true or models[model] then return end
    local node={model=model,entries={},connections={},state=State.Create(Profile.HitsToDeplete,Profile.HitsToDeplete*Profile.OrePerHit)}
    for _,part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") and part.CanQuery and part.CanCollide then
            table.insert(node.entries,{part=part,node=node})
        end
    end
    if #node.entries==0 then return end
    models[model]=node
    model:SetAttribute("Game1GatheringHP",Profile.HitsToDeplete)
    model:SetAttribute("Game1GatheringMaxHP",Profile.HitsToDeplete)
    model:SetAttribute("Game1GatheringDepleted",false)
    track(node)
    -- Fragments are static authored scenery. Changes of membership stop/rebind.
    table.insert(node.connections,model.AncestryChanged:Connect(function()
        if not model:IsDescendantOf(workspace) then remove(model) end
    end))
    table.insert(node.connections,model:GetAttributeChangedSignal(Profile.DepositTag):Connect(function()
        if model:GetAttribute(Profile.DepositTag)~=true then remove(model) end
    end))
end
local function deplete(node)
    for _,entry in ipairs(node.entries) do index:Remove(entry) end
    node.hidden={}
    for _,part in ipairs(node.model:GetDescendants()) do
        if part:IsA("BasePart") then
            node.hidden[part]={part.Transparency,part.CanCollide,part.CanTouch,part.CanQuery}
            part.Transparency=1;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false
        end
    end
    node.model:SetAttribute("Game1GatheringDepleted",true)
    node.timer=task.delay(Profile.RespawnSeconds,function()
        node.timer=nil
        if models[node.model]~=node then return end
        restore(node);node.state.Reset();node.model:SetAttribute("Game1GatheringHP",Profile.HitsToDeplete);node.model:SetAttribute("Game1GatheringDepleted",false);track(node)
    end)
end
function Service.Start()
    if started then return end
    local normal=Catalog.GetBySlug(Profile.NormalItemSlug)
    local crystal=Catalog.GetBySlug(Profile.CrystalItemSlug)
    if not normal or normal.kind~="material" or normal.retired or not crystal or crystal.kind~="material"
        or crystal.retired or normal.id==crystal.id then warn("[game1][ore] Ore templates missing");return end
    normalItemId,crystalItemId=normal.id,crystal.id;started=true
    CS:GetInstanceAddedSignal(Profile.DepositTag):Connect(observe)
    CS:GetInstanceRemovedSignal(Profile.DepositTag):Connect(remove)
    for _,model in ipairs(CS:GetTagged(Profile.DepositTag)) do observe(model) end
end
function Service.TryHit(player,character,root,reach,arcAngle,padding,facing)
    if not started or index.count==0 or player.Character~=character
        or tostring(character:GetAttribute("EquippedWeaponType") or "")~=""
        or tostring(character:GetAttribute("EquippedWeaponBalanceId") or "")~=""
        or character:GetAttribute("Game1GameplayTestOwner")~=nil or player:GetAttribute("Game1GameplayTestActive")==true then return false end
    local origin=root.Position
    local near=index:QueryRadius(origin.X,origin.Z,reach)
    if not next(near) then return false end
    local minY,maxY=Query.Height(root,padding)
    local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude;params.FilterDescendantsInstances={character};params.RespectCanCollide=true;params.IgnoreWater=false
    local chest=origin+Vector3.new(0,math.min(1,root.Size.Y*.25),0)
    local forward=Vector3.new(facing.X,0,facing.Z)
    if forward.Magnitude<.01 then return false end
    local best,bestPos,bestPart,bestDist=nil,nil,nil,math.huge
    for entry in pairs(near) do
        local node,part=entry.node,entry.part
        if not node.hidden and node.model.Parent and part.Parent and part.CanQuery and part.CanCollide then
            local contact=Arc.Contact(part.CFrame,part.Size,origin,facing,reach,arcAngle,minY,maxY)
            if contact then
                -- Box is only the broad geometry. Confirm the real rock collision
                -- surface (including obstruction) using a bounded line into it.
                local displacement=contact-chest
                if displacement.Magnitude>.001 then
                    local hit=workspace:Raycast(chest,displacement.Unit*(displacement.Magnitude+.65),params)
                    -- Faceted unions can be hollow at the nearest box corner.
                    -- Probe toward the center in that case, but still accept
                    -- only a real surface within the original arc and reach.
                    if not hit then hit=workspace:Raycast(chest,part.Position-chest,params) end
                    if hit and hit.Instance:IsDescendantOf(node.model) and hit.Instance.CanQuery and hit.Instance.CanCollide then
                        local delta=hit.Position-origin;local flat=Vector3.new(delta.X,0,delta.Z);local dist=flat.Magnitude
                        if dist<=reach+.001 and hit.Position.Y>=minY-.001 and hit.Position.Y<=maxY+.001
                           and (dist<.001 or arcAngle>=360 or forward.Unit:Dot(flat.Unit)>=math.cos(math.rad(arcAngle*.5))-.001)
                           and (not best or dist<bestDist or (dist==bestDist and node.model:GetFullName()<best.model:GetFullName())) then
                            best,bestPos,bestPart,bestDist=node,hit.Position,hit.Instance,dist
                        end
                    end
                end
            end
        end
    end
    if not best then return false end
    -- One mutually exclusive server roll per valid hit. The remaining percentage
    -- is a valid no-loot hit; a failed inventory grant never depletes the deposit.
    local roll=random:NextNumber(0,100)
    local itemId=if roll<Profile.NormalOreChance then normalItemId
        elseif roll<Profile.NormalOreChance+Profile.CrystalOreChance then crystalItemId else nil
    local accepted,depleted,progress=best.state.Hit(player,1,function(owner)return owner.Parent==Players end,function(awards)
        return itemId==nil or Inventory.GrantBatch(itemId,awards)
    end)
    if not accepted then return false end
    best.model:SetAttribute("Game1GatheringHP",Profile.HitsToDeplete-progress)
    local back=Vector3.new(origin.X-bestPos.X,0,origin.Z-bestPos.Z)
    if back.Magnitude<.01 then back=forward*-1 end
    Sway.OreImpact(bestPos,best.model:GetAttribute("OreVisualColor")=="Violet" and "Violet" or "Turquoise",back.Unit)
    Audio.Ore(bestPos)
    if depleted then deplete(best) end
    return true
end
return table.freeze(Service)
