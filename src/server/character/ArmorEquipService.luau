local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Registry = require(Shared.character:WaitForChild("ArmorSetRegistry"))
local Characters = require(Shared.character:WaitForChild("CharacterRegistry"))
local Balance = require(Shared.balance:WaitForChild("Balance"))
local Assets = require(script.Parent:WaitForChild("CharacterSpawnAssets"))
local Stats = require(script.Parent:WaitForChild("CharacterStatsService"))
local Skin = require(Shared.rig:WaitForChild("SkinnedMeshConnection"))
local Armor = {}
local slots = {upper=true,lower=true,gloves=true,boots=true,armor=true}
local busy = setmetatable({}, {__mode="k"})

function Armor.ResolveItem(item)
    if not item or item.kind~="armor" or item.retired then return nil end
    local set=Registry.sets[item.modelSlug]
    local profile=Balance.Armor(item.balanceId)
    if not set or not profile or next(set.archetypes)==nil then return nil end
    return {set=set,profile=profile}
end

local function baseRecipe(id)
    for _, row in ipairs(Characters.archetypes) do
        if row.id==id then return row.assembly end
    end
end

local function replace(character, recipe)
    local visual=character:FindFirstChild("Visual")
    local rig=visual and visual:FindFirstChild("ImportedRig")
    local carrier=rig and rig:FindFirstChild("rig_carrier")
    if not carrier or not carrier:IsA("MeshPart") or tostring(recipe.rig.asset_id)~=character:GetAttribute("CharacterRigAssetId") then return false,"armor_rig_unavailable" end
    local parent=character.Parent
    local ok, staged=Assets.Build({schema_version=2,ready=true,rig=recipe.rig,parts=recipe.parts})
    if not ok then return false,"armor_model_unavailable" end
    if character.Parent~=parent or (parent and (character:GetAttribute("LifeState")~="Alive" or character:GetAttribute("AttackEndsAt")~=nil)) then staged:Destroy();return false,"character_changed" end
    local stagingRig=staged:FindFirstChild("ImportedRig")
    local stagingCarrier=stagingRig and stagingRig:FindFirstChild("rig_carrier")
    local inserted={}
    local previous={}
    for _,mesh in ipairs(rig:GetChildren()) do
        if mesh:IsA("MeshPart") and slots[mesh:GetAttribute("CharacterPartSlot")] then table.insert(previous,mesh) end
    end
    local valid, failure=pcall(function()
        assert(stagingCarrier,"missing staging carrier")
        for _, mesh in ipairs(stagingRig:GetChildren()) do
            if mesh:IsA("MeshPart") and slots[mesh:GetAttribute("CharacterPartSlot")] then
                local relative=stagingCarrier.CFrame:ToObjectSpace(mesh.CFrame)
                local nextMesh=mesh:Clone()
                for _,obj in ipairs(nextMesh:GetDescendants()) do
                    if obj:IsA("JointInstance") or obj:IsA("WeldConstraint") then obj:Destroy() end
                end
                table.insert(inserted,nextMesh)
                nextMesh.CFrame=carrier.CFrame*relative
                nextMesh.Parent=rig
                Skin.Connect(rig,carrier,nextMesh,"CharacterSkinWeld")
            end
        end
    end)
    staged:Destroy()
    if not valid then
        for _,mesh in ipairs(inserted) do mesh:Destroy() end
        warn("[game1][armor]",failure)
        return false,"armor_model_unavailable"
    end
    -- No yield between commit of new visible pieces and removal of previous pieces.
    for _, mesh in ipairs(previous) do mesh:Destroy() end
    return true
end

local function apply(character,item,instanceId)
    local id=character:GetAttribute("CharacterArchetype")
    local base=baseRecipe(id)
    if not base or not base.ready then return false,"armor_rig_unavailable" end
    local recipe,profile
    if item then
        local resolved=Armor.ResolveItem(item)
        if not resolved then return false,"item_equipment_unavailable" end
        profile=resolved.profile
        local _,required=Balance.Grade.ForLevel(profile.level)
        if (character:GetAttribute("Level") or 1)<required then return false,"armor_level_required" end
        recipe=resolved.set.archetypes[id]
        if not recipe then return false,"armor_rig_unavailable" end
    else
        local parts={}
        for slot in pairs(slots) do parts[slot]=base.parts[slot] end
        recipe={rig=base.rig,parts=parts}
    end
    local ok,reason=replace(character,recipe)
    if not ok then return false,reason end
    if profile then
        Stats.SetModifierSource(character,"armor",{MaxHP=profile.hp,Damage=profile.damage or 0,AttackSpeed=profile.attackSpeedDelta or 0,RunSpeed=profile.runSpeedDelta or 0,CritChanceFlat=profile.critChance or 0})
    else
        Stats.ClearModifierSource(character,"armor")
    end
    character:SetAttribute("EquippedArmorInstanceId",instanceId)
    character:SetAttribute("EquippedArmorSetId",if item then item.modelSlug else nil)
    return true
end

function Armor.Apply(character,item,instanceId)
    if busy[character] then return false,"economy_busy" end
    busy[character]=true
    character:SetAttribute("PendingArmorInstanceId",instanceId)
    local ok,accepted,reason=pcall(apply,character,item,instanceId)
    character:SetAttribute("PendingArmorInstanceId",nil)
    busy[character]=nil
    if not ok then warn("[game1][armor]",accepted);return false,"equip_failed" end
    return accepted,reason
end
function Armor.ClearInvalid(character)
    local ok=Armor.Apply(character,nil,nil)
    if not ok then
        Stats.ClearModifierSource(character,"armor")
        character:SetAttribute("EquippedArmorInstanceId",nil)
        character:SetAttribute("EquippedArmorSetId",nil)
    end
end
return table.freeze(Armor)
