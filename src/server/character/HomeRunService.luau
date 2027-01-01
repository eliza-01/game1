--!strict
-- The server owns zone membership and one independent, non-cast speed buff.
-- Five canonical locations; never infer peace from a player's client or from
-- transient Workspace marker Parts removed by Runtime compilation.
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local World=Shared:WaitForChild("world")
local Registry=require(World:WaitForChild("LocationRegistry"))
local ZoneIndex=require(World:WaitForChild("ZoneVolumeIndex"))
local SpatialRoot=require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Buff=require(Shared:WaitForChild("combat"):WaitForChild("BuffDefinitions")).HomeRun
local Stats=require(script.Parent:WaitForChild("CharacterStatsService"))
local Service={}
local profiles={
    ["location-32ce76c450155f33abaa81480ac0cb0f"]={priority=1}, -- Hub
    ["location-71c6c21034a9518f821d7e37fa31e4aa"]={priority=1}, -- Forest
    ["location-ba08b87797365e43badad2348d1251bb"]={priority=1}, -- Desert
    ["location-1d13457c3d80515fbcb4ebdd2e5c3260"]={priority=1}, -- Winter
    ["location-6cc4d06258b05614afe92d16a4ac690f"]={priority=1}, -- Burnt Lands
}
local tracked: {[Player]: Model}={}
local started=false
local SOURCE="home-run"

local function clear(player: Player)
    local previous=tracked[player]
    tracked[player]=nil
    if previous and previous.Parent then
        Stats.ClearModifierSource(previous,SOURCE)
        previous:SetAttribute("BuffActive_home_run",nil)
    end
end

function Service.Start()
    if started then return end
    started=true
    local zones=ZoneIndex.Compile(Registry.records,profiles,game.PlaceId)
    local function update(player: Player)
        local character=player.Character
        local root=SpatialRoot.Get(player)
        if not character or not root or character:GetAttribute("CustomCharacter")~=true
            or character:GetAttribute("LifeState")~="Alive"
            or character:GetAttribute("BaseRunSpeed")==nil
            or not ZoneIndex.Find(zones,root.Position) then
            clear(player)
            return
        end
        if tracked[player]~=character or character:GetAttribute("BuffActive_home_run")~=true then
            clear(player)
            Stats.SetModifierSource(character,SOURCE,{RunSpeedMultiplier=Buff.power})
            tracked[player]=character
            character:SetAttribute("BuffActive_home_run",true)
        end
    end
    Players.PlayerRemoving:Connect(clear)
    -- Bounded per-player membership audit; no per-zone events or refresh
    -- timers. Only actual transitions change stats/replicate attributes.
    local elapsed=0
    RunService.Heartbeat:Connect(function(dt)
        elapsed+=dt
        if elapsed<.15 then return end
        elapsed=0
        for _,player in ipairs(Players:GetPlayers()) do update(player) end
    end)
    for _,player in ipairs(Players:GetPlayers()) do update(player) end
end

return table.freeze(Service)
