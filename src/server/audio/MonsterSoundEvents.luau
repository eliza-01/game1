-- Only discrete gameplay events are sent; footsteps / animation cues are local.
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local Data=require(Shared:WaitForChild("audio"):WaitForChild("SoundCueData"))
local DamageSignals=require(script.Parent.Parent.combat:WaitForChild("ActorDamageSignals"))
local Index=require(script.Parent.Parent.actor:WaitForChild("PlayerSpatialIndex"))
local Root=require(script.Parent.Parent.actor:WaitForChild("ActorTargetRoot"))
local Events={}
local remote
local last=setmetatable({}, {__mode="k"})
function Events.Has(model,event)
    local actor=model and model:GetAttribute("Game1MonsterRuntime")==true and Data[model:GetAttribute("MonsterSlug") or ""]
    return actor and actor.events[event] or nil
end
function Events.Emit(model,event)
    if not remote or not model or not model.Parent then return end
    local cue=Events.Has(model,event)
    if not cue then return end
    local root=model:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then return end
    local position=root.Position
    local radius=0
    for _, variant in ipairs(cue.variants) do radius=math.max(radius,variant.distance) end
    local now=os.clock();local history=last[model]
    if not history then history={};last[model]=history end
    if now-(history[event] or -math.huge)<0.06 then return end
    history[event]=now
    for _, player in ipairs(Index.Query(position,radius+16)) do
        local target=Root.Get(player.Character)
        -- Camera may be offset from the avatar; use conservative listener margin.
        if target and (target.Position-position).Magnitude<=radius+16 then remote:FireClient(player,model,event) end
    end
end
function Events.Start()
    if remote then return end
    local enabled=false
    for _, actor in pairs(Data) do if next(actor.events) then enabled=true;break end end
    if not enabled then return end
    local folder=ReplicatedStorage:FindFirstChild("Game1Remotes")
    if not folder then folder=Instance.new("Folder");folder.Name="Game1Remotes";folder.Parent=ReplicatedStorage end
    remote=Instance.new("RemoteEvent");remote.Name="MonsterSoundCue";remote.Parent=folder
    DamageSignals.Event:Connect(function(attacker,target,_,applied)
        if applied>0 then
            -- Existing poison/bleed may still tick after its caster dies.
            if attacker and attacker.Parent and attacker:GetAttribute("LifeState")=="Alive" then Events.Emit(attacker,"hit") end
            Events.Emit(target,"damage")
        end
    end)
end
return table.freeze(Events)
