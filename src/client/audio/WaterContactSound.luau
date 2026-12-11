-- One Common splash bank for all actors. Local movement owns swimming;
-- nearby replicated actors use the existing indexed water/floor policy.
local Players=game:GetService("Players")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Data=require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local Contact=require(Shared:WaitForChild("character"):WaitForChild("SurfaceSwimmingContact"))
local Index=require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcClientSpatialIndex"))
local Engine=require(script.Parent:WaitForChild("SoundEngine"))
local Water={}
local started=false
local enter=Data.cues[Data.events.waterenter or ""]
local exit=Data.cues[Data.events.waterexit or ""]
local REMOTE_INTERVAL=.25
local MAX_REMOTE=32
local TELEPORT=24
local function rootOf(model)
    local root=model:FindFirstChild("NavigationRoot") or model:FindFirstChild("HumanoidRootPart")
    return root and root:IsA("BasePart") and root or nil
end
local function alive(model)
    return model and model.Parent and model:GetAttribute("LifeState")=="Alive"
end
-- First observation, respawn, teleport, and streaming in/out only reset the
-- baseline. Two consecutive samples reject one-tick shore jitter.
local function observe(record,root,wet,position,dt,hold,priority)
    local p=root.Position
    if not record or record.root~=root or (p-record.position).Magnitude>TELEPORT then
        return {root=root,position=p,wet=wet,age=0}
    end
    record.position=p
    record.age=record.age+dt
    if record.age<hold then record.wet=wet;record.pending=nil;return record end
    if record.wet==wet then record.pending=nil;return record end
    if record.pending~=wet then record.pending=wet;return record end
    record.wet=wet;record.pending=nil
    local cue
    if wet then cue=enter else cue=exit end
    -- Use the pooled fixed-point contact voice, not a delayed attached sound;
    -- this cannot overwrite an idle warmed footstep Audio ID.
    if cue then Engine.PlaySpatial(p,cue,"Characters",priority,position) end
    return record
end
function Water.Start()
    if started or (not enter and not exit) then return end
    started=true
    local radius=0
    for _,cue in pairs({enter,exit}) do
        for _,variant in ipairs(cue.variants) do
            if variant.volume>0 then radius=math.max(radius,variant.distance) end
        end
    end
    if radius<=0 then return end
    -- Only configured splash groups, using the existing bounded typed preloader.
    local cues={}
    if enter then cues[#cues+1]=enter end
    if exit then cues[#cues+1]=exit end
    Engine.WarmCues(cues,Engine.Priority.OwnWater)
    local own,records=nil,{}
    local elapsed=REMOTE_INTERVAL
    Engine.Subscribe(function(dt,position)
        if not position then own=nil;table.clear(records);return end
        local character=Players.LocalPlayer.Character
        if alive(character) then
            local root=rootOf(character)
            local swimming=character:GetAttribute("Swimming")
            if root and type(swimming)=="boolean" then
                own=observe(own,root,swimming,position,dt,.15,Engine.Priority.OwnWater)
            else own=nil end
        else own=nil end
        elapsed=elapsed+dt
        if elapsed<REMOTE_INTERVAL then return end
        local delta=elapsed;elapsed=0
        local candidates={}
        local function add(model)
            if model==character or not alive(model) then return end
            local root=rootOf(model)
            if not root then return end
            local distance=(root.Position-position).Magnitude
            if distance<=radius then candidates[#candidates+1]={model=model,root=root,distance=distance} end
        end
        for _,player in ipairs(Players:GetPlayers()) do add(player.Character) end
        for model in pairs(Index.Query(position,radius)) do add(model) end
        table.sort(candidates,function(a,b)return a.distance<b.distance end)
        local keep={}
        for i=1,math.min(#candidates,MAX_REMOTE) do
            local c=candidates[i]
            local wet=Contact.AudioSurface(c.model,c.root)~=nil
            keep[c.model]=observe(records[c.model],c.root,wet,position,delta,REMOTE_INTERVAL,Engine.Priority.Character)
        end
        records=keep
    end)
end
return table.freeze(Water)
