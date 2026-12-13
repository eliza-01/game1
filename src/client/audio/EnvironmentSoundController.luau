-- Client-local zone ambience and real environment event bindings.
local Players=game:GetService("Players")
local Lighting=game:GetService("Lighting")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Audio=Shared:WaitForChild("audio")
local World=Shared:WaitForChild("world")
local Data=require(Audio:WaitForChild("SoundEnvironmentData"))
local Registry=require(World:WaitForChild("LocationRegistry"))
local Index=require(World:WaitForChild("ZoneVolumeIndex"))
local Engine=require(script.Parent:WaitForChild("SoundEngine"))
local Track=require(script.Parent:WaitForChild("EnvironmentAudioTrack"))
local Controller={}
local started=false
local random=Random.new()
function Controller.PlayEvent(name,gain)
    local cue=Data.cues[Data.events[name] or ""]
    if cue then return Engine.PlayLocal(cue,"Ambience",Engine.Priority.Ambient,gain,name) end
    return false
end
function Controller.Start()
    if started then return end
    started=true
    local rows=Index.Compile(Registry.records,Data.zones,game.PlaceId)
    if #rows==0 and not Data.events.dawn and not Data.events.nightfall then return end
    local music=Track.new(Engine,"Music")
    local ambient=Track.new(Engine,"Ambience")
    local elapsed=.25
    local active,day=nil,nil
    local nextRandom=0
    local fade=2
    Engine.Subscribe(function(dt)
        elapsed=elapsed+dt
        if elapsed>=.25 then
            local delta=elapsed;elapsed=0
            local clock=Lighting.ClockTime
            local isDay=clock>=6 and clock<18
            if day~=nil and day~=isDay then Controller.PlayEvent(isDay and "dawn" or "nightfall") end
            local character=Players.LocalPlayer.Character
            local root=character and (character:FindFirstChild("RootCollider") or character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("NavigationRoot"))
            local row=Index.Find(rows,root and root.Position)
            if row~=active or day~=isDay then
                local profile=row and row.profile
                fade=profile and profile.fade or fade
                music:Set(profile and Data.cues[profile.music or ""],fade,profile and profile.volume)
                local ambience=nil
                if profile then
                    if isDay then ambience=Data.cues[profile.day or ""] else ambience=Data.cues[profile.night or ""] end
                end
                ambient:Set(ambience,fade,profile and profile.volume)
                if row~=active then nextRandom=profile and random:NextNumber(profile.intervalMin,profile.intervalMax) or 0 end
                active=row
            end
            day=isDay
            local p=active and active.profile
            if p and p.random then
                nextRandom=nextRandom-delta
                if nextRandom<=0 then
                    Engine.PlayLocal(Data.cues[p.random],"Ambience",Engine.Priority.Ambient,p.volume,"random")
                    nextRandom=random:NextNumber(p.intervalMin,p.intervalMax)
                end
            end
        end
        music:Update(dt);ambient:Update(dt)
    end)
end
return table.freeze(Controller)
