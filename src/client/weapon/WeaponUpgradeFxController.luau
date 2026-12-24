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
            if not settings or not (settings.flame or settings.glow) then continue end
            local actorRoot=SpatialRoot.Get(player)
            local distance=if player==localPlayer then -1 elseif root and actorRoot then (root.Position-actorRoot.Position).Magnitude else math.huge
            if distance>90 then continue end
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
        for i=1,math.min(12,#candidates) do
            local row=candidates[i];wanted[row.model]=true
            local allowLight=row.rank>=lightMinRank and row.settings.light==true and row.settings.lightBrightness>0
                and row.lightAnchor~=nil and row.distance<=LIGHT_DISTANCE and lightCount<MAX_LIGHTS and not litActors[row.actor]
            if allowLight then lightCount+=1;litActors[row.actor]=true end
            local existing=active[row.model]
            if existing and (existing.settings~=row.settings or not existing.fx.IsValid()) then remove(row.model);existing=nil end
            if not existing then
                local fx=Preview.Create(row.model,texture)
                if fx then fx.Apply(row.settings,allowLight);active[row.model]={fx=fx,settings=row.settings,lightAllowed=allowLight} end
            elseif existing.lightAllowed~=allowLight then
                existing.fx.Apply(row.settings,allowLight);existing.lightAllowed=allowLight
            end
        end
        for model in pairs(active) do if not wanted[model] then remove(model) end end
    end
    gui:GetAttributeChangedSignal("Game1WeaponFxPreviewActive"):Connect(refresh)
    task.spawn(function() while true do refresh();task.wait(.5) end end)
end
return table.freeze(Controller)
