-- One server-owned discrete presentation event. No client requests or polling.
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Cues=require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("audio"):WaitForChild("CombatContactCues"))
local Index=require(script.Parent.Parent.actor:WaitForChild("PlayerSpatialIndex"))
local Root=require(script.Parent.Parent.actor:WaitForChild("ActorTargetRoot"))
local Events={}
local remote
function Events.Start()
    if remote or not Cues.HasContacts() then return end
    local folder=ReplicatedStorage:FindFirstChild("Game1Remotes")
    if not folder then folder=Instance.new("Folder");folder.Name="Game1Remotes";folder.Parent=ReplicatedStorage end
    local existing=folder:FindFirstChild("CombatContactAudio")
    if existing then assert(existing:IsA("UnreliableRemoteEvent"),"Invalid combat contact remote");remote=existing;return end
    remote=Instance.new("UnreliableRemoteEvent")
    remote.Name="CombatContactAudio";remote.Parent=folder
end
function Events.HasWorld(weaponType) return Cues.HasWorld(Cues.Profile(weaponType)) end
function Events.Publish(ref,position)
    if not remote or not ref or typeof(position)~="Vector3" then return end
    local radius=Cues.Radius(ref)
    if radius<=0 then return end
    local margin=radius+16
    for _,player in ipairs(Index.Query(position,margin)) do
        local root=Root.Get(player.Character)
        if root and (root.Position-position).Magnitude<=margin then remote:FireClient(player,ref,position) end
    end
end
function Events.Ore(position)
    Events.Publish(Cues.Ore(),position)
end
function Events.Actor(position,weaponType)
    Events.Publish(Cues.Actor(Cues.Profile(weaponType)),position)
end
function Events.World(contact,weaponType)
    if not contact or not remote then return end
    Events.Publish(Cues.World(Cues.Profile(weaponType),contact.part,contact.material),contact.position)
end
return table.freeze(Events)
