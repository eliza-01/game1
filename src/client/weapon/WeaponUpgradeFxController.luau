-- Local presentation of server-committed ranks. Bounded nearest-model LOD;
-- no network. The same renderer powers FX Debug; world lights have a stricter LOD.
local Players=game:GetService("Players")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Policy=require(Shared:WaitForChild("weapon"):WaitForChild("UpgradePolicy"))
local Catalog=require(Shared:WaitForChild("weapon"):WaitForChild("EnchantPresetData"))
local Preview=require(script.Parent:WaitForChild("WeaponFxPreview"))
local Fire=require(Shared:WaitForChild("world"):WaitForChild("BlockFireProfile"))
local SpatialRoot=require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Controller={}
local MAX_LIGHTS=4
local LIGHT_DISTANCE=35
local MAX_SPIRALS=6
local SPIRAL_DISTANCE=35
function Controller.Start()
    if not Catalog.upgrade or next(Catalog.upgrade.bindings)==nil then return end
    local localPlayer=Players.LocalPlayer
    local gui=localPlayer:WaitForChild("PlayerGui")
    local active={}
    local lightMinRank=(Catalog.presentation and Catalog.presentation.lightMinRank) or 7
    local texture=Fire.texture(workspace:GetAttribute(Fire.textureKey)) or Fire.defaultTexture
    local function remove(model)
        local state=active[model];if state then state.fx.Destroy();active[model]=nil end
    end
    local function refresh()
        local root=SpatialRoot.Get(localPlayer)
        local candidates={}
        for _,player in ipairs(Players:GetPlayers()) do
            local actor=player.Character
            if not actor or not actor.Parent or actor:GetAttribute("LifeState")~="Alive" then continue end
            if player==localPlayer and gui:GetAttribute("Game1WeaponFxPreviewActive") then continue end
            local rank=actor:GetAttribute("EquippedWeaponUpgradeRank") or 0
            local slug=actor:GetAttribute("EquippedWeaponItemSlug")
            local settings=Policy.Preset(Catalog,slug,rank)
            if not settings or not (settings.flame or settings.glow or settings.spiral) then continue end
            local actorRoot=SpatialRoot.Get(player)
            local distance=if player==localPlayer then -1 elseif root and actorRoot then (root.Position-actorRoot.Position).Magnitude else math.huge
            if distance>90 or (not (settings.flame or settings.glow) and distance>SPIRAL_DISTANCE) then continue end
            for _,name in {"EquippedWeapon","EquippedWeaponLeft"} do
                local model=actor:FindFirstChild(name)
                if model and model:IsA("Model") and model:GetAttribute("Game1WeaponAttachment")==true
                    and model:GetAttribute("WeaponSlug")==actor:GetAttribute("EquippedWeaponSlug") then
                    table.insert(candidates,{model=model,settings=settings,distance=distance,rank=rank,actor=actor,lightAnchor=actorRoot})
                end
            end
        end
        table.sort(candidates,function(a,b)return a.distance<b.distance end)
        local wanted={}
        local litActors,lightCount={},0
        local spiralCount,renderCount=0,0
        for _,row in ipairs(candidates) do
            if renderCount>=12 then break end
            local allowSpiral=row.settings.spiral==true and row.distance<=SPIRAL_DISTANCE and spiralCount<MAX_SPIRALS
            if allowSpiral then spiralCount+=1 end
            if not (row.settings.flame or row.settings.glow or allowSpiral) then continue end
            wanted[row.model]=true;renderCount+=1
            local allowLight=(row.settings.flame or row.settings.glow) and row.rank>=lightMinRank and row.settings.light==true and row.settings.lightBrightness>0
                and row.lightAnchor~=nil and row.distance<=LIGHT_DISTANCE and lightCount<MAX_LIGHTS and not litActors[row.actor]
            if allowLight then lightCount+=1;litActors[row.actor]=true end
            local existing=active[row.model]
            if existing and (existing.settings~=row.settings or not existing.fx.IsValid()) then remove(row.model);existing=nil end
            if not existing then
                local fx=Preview.Create(row.model,texture)
                if fx then fx.Apply(row.settings,allowLight,allowSpiral);active[row.model]={fx=fx,settings=row.settings,lightAllowed=allowLight,spiralAllowed=allowSpiral} end
            elseif existing.lightAllowed~=allowLight or existing.spiralAllowed~=allowSpiral then
                existing.fx.Apply(row.settings,allowLight,allowSpiral);existing.lightAllowed=allowLight;existing.spiralAllowed=allowSpiral
            end
        end
        for model in pairs(active) do if not wanted[model] then remove(model) end end
    end
    gui:GetAttributeChangedSignal("Game1WeaponFxPreviewActive"):Connect(refresh)
    task.spawn(function() while true do refresh();task.wait(.5) end end)
end
return table.freeze(Controller)
