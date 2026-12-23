-- Server-authoritative fishing sessions. Client sends only start/stop intent.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local Shared=RS:WaitForChild("Game1Shared")
local Fishing=Shared:WaitForChild("fishing")
local Profile=require(Fishing.FishingProfile)
local Water=require(Fishing.FishingWater)
local Policy=require(Fishing.FishingCatchPolicy)
local AnimationPlan=require(Fishing.FishingAnimationPlan)
local Spatial=require(Shared.character.CharacterSpatialRoot)
local Inventory=require(script.Parent.Parent.inventory.ItemInventoryService)
local Rewards=require(script.Parent.Parent.inventory.RewardReceipts)
local WorldAudio=require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("WorldInteractionEvents"))
local Cycle=require(script.Parent.FishingCycle)
local Visual=require(script.Parent.FishingPresentation)
local Service={}
local sessions,lastStart,display={}, {}, {}
local random=Random.new()
local animationRandom=Random.new()
local timingRandom=Random.new()
local remote
local PHASE="Game1FishingPhase"
local PRESENTATION="Game1FishingPresentation"
local phaseSound=table.freeze({fly="fishing_cast",wait="fishing_wait",pull="fishing_pull",["end"]="fishing_end"})
local function eligible(player,character)
    return player.Parent==Players and player.Character==character and character
        and character:GetAttribute("CustomCharacter")==true and character:GetAttribute("LifeState")=="Alive"
        and character:GetAttribute("SkillStunned")~=true and character:GetAttribute("AttackEndsAt")==nil
        and character:GetAttribute("SkillCastMovementSerial")==nil
        and player:GetAttribute("Game1GameplayTestActive")~=true and character:GetAttribute("Game1GameplayTestOwner")==nil
        and Inventory.IsTransactionalAvailable()
end
local function bestRod(rows,character,readyOnly)
    return Policy.BestRod(rows,tonumber(character:GetAttribute("Level")) or 1,
        character:GetAttribute("EquippedItemInstanceId"),readyOnly)
end
local function sameRod(character,s)
    return character:GetAttribute("EquippedItemInstanceId")==s.instanceId
        and character:GetAttribute("EquippedWeaponType")=="fishing_rod"
        and character:GetAttribute("EquippedWeaponBalanceId")==s.rod.id
end
local function clearBobber(s)
    if s.bobber then s.bobber:Destroy();s.bobber=nil end
end
local function stop(player,reason)
    local s=sessions[player]
    if s then s.cycle.Stop(reason) end
end
local function begin(player,character)
    if sessions[player] or not eligible(player,character) then return end
    local now=os.clock()
    if now-(lastStart[player] or -math.huge)<.4 then return end
    lastStart[player]=now
    local root=Spatial.Get(player)
    if not root or root.AssemblyLinearVelocity.Magnitude>2 then return end
    local rows=Inventory.Snapshot(player)
    local rod,owned=bestRod(rows,character,true)
    if not rod then
        remote:FireClient(player,if bestRod(rows,character,false) then "rod_model_required" else "rod_required")
        return
    end
    local entry=Water.Find(character,root)
    local point=entry and Water.CastPoint(character,root,entry)
    if not point then remote:FireClient(player,"water_required");return end
    local animation=AnimationPlan.Create(character,animationRandom)
    if not animation then remote:FireClient(player,"animation_required");return end
    local s={character=character,root=root,origin=root.Position,entry=entry,point=point,rod=rod,instanceId=owned.instanceId,links={}}
    if not sameRod(character,s) then
        local equipped=Inventory.EquipOwnedItem(player,character,s.instanceId)
        if not equipped or not sameRod(character,s) then remote:FireClient(player,"rod_equip_failed");return end
    end
    sessions[player]=s
    local function valid()
        if sessions[player]~=s or not eligible(player,character) or Spatial.Get(player)~=root
            or not sameRod(character,s) or (root.Position-s.origin).Magnitude>1.5 then return false end
        local current=Water.Find(character,root)
        return current~=nil and (current-s.entry).Magnitude<=2 and Water.CastPointValid(character,root,s.point)
    end
    s.cycle=Cycle.Create(Profile,{delay=task.delay,cancel=task.cancel},{
        valid=valid,
        phase=function(phase)
            if phase=="fly" then clearBobber(s) end
            character:SetAttribute(PHASE,phase)
            character:SetAttribute(PRESENTATION,phase.."|"..tostring(animation[phase].variant))
            local cue=phaseSound[phase]
            if cue then WorldAudio.EmitAt(cue,root.Position) end
        end,
        bobber=function()
            s.bobber=Visual.Bobber(s.point)
            WorldAudio.EmitAt("fishing_land",s.point)
        end,
        tug=function()
            Visual.Tug(s.bobber,s.point)
            WorldAudio.EmitAt("fishing_tug",s.point)
        end,
        result=function()
            clearBobber(s)
            local current,owned=bestRod(Inventory.Snapshot(player),character,true)
            if not current or not owned or owned.instanceId~=s.instanceId or current.id~=s.rod.id then return false end
            local catch=Policy.Roll(s.rod,random)
            if not catch then
                Rewards.FishingMiss(player,character)
                WorldAudio.EmitAt("fishing_miss",root.Position)
                return true
            end
            local ok=Inventory.GrantFish(player,catch.itemId,catch.quality)
            if not ok then return false end
            if display[player] then display[player]:Destroy() end
            display[player]=Visual.Fish(character,root,catch.species.id)
            WorldAudio.EmitAt("fishing_catch",root.Position)
            return true
        end,
        stop=function(reason)
            if sessions[player]~=s then return end
            sessions[player]=nil
            if reason=="requested" then WorldAudio.EmitAt("fishing_stop",root.Position) end
            clearBobber(s)
            for _,link in s.links do link:Disconnect() end
            character:SetAttribute(PRESENTATION,nil)
            character:SetAttribute(PHASE,nil)
        end,
    },animation,timingRandom)
    for _,attribute in {"LifeState","SkillStunned","SkillCastMovementSerial","AttackEndsAt","EquippedItemInstanceId","EquippedWeaponType","EquippedWeaponBalanceId"} do
        table.insert(s.links,character:GetAttributeChangedSignal(attribute):Connect(function()
            if not eligible(player,character) or not sameRod(character,s) then stop(player,"interrupted") end
        end))
    end
    table.insert(s.links,player.CharacterRemoving:Connect(function(removed)
        if removed==character then stop(player,"character_removed") end
    end))
    s.cycle.Start()
end
function Service.Start()
    if remote then return end
    local remotes=RS:WaitForChild("Game1Remotes")
    WorldAudio.Start(remotes)
    remote=Instance.new("RemoteEvent");remote.Name="FishingAction";remote.Parent=remotes
    remote.OnServerEvent:Connect(function(player,action,character)
        if character~=player.Character then return end
        if action=="stop" then stop(player,"requested")
        elseif action=="start" then begin(player,character) end
    end)
    Players.PlayerRemoving:Connect(function(player)
        stop(player,"leaving");lastStart[player]=nil
        if display[player] then display[player]:Destroy();display[player]=nil end
    end)
end
return table.freeze(Service)
