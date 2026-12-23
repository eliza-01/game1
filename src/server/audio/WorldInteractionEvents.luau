-- Output only: publish after an existing world transaction/transition succeeds.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Cues = require(Shared:WaitForChild("audio"):WaitForChild("WorldInteractionCues"))
local Actor = script.Parent.Parent:WaitForChild("actor")
local Index = require(Actor:WaitForChild("PlayerSpatialIndex"))
local Root = require(Actor:WaitForChild("ActorTargetRoot"))
local WorldAudio = {}
local remote

function WorldAudio.Start(folder)
    if remote or not Cues.HasShots() then return end
    local channel = folder:FindFirstChild(Cues.RemoteName)
    if channel then
        if channel:IsA("UnreliableRemoteEvent") then remote = channel end
        return
    end
    channel = Instance.new("UnreliableRemoteEvent")
    channel.Name = Cues.RemoteName
    channel.Parent = folder
    remote = channel
end

function WorldAudio.EmitAt(name, position)
    if not remote then return end
    local row = Cues.Shot(name)
    if not row then return end
    -- Camera offset can make a listener audible beyond the player's root.
    -- The shared client pool still applies the exact mix range at the camera.
    local range = row.radius + 16
    for _, player in ipairs(Index.Query(position, range)) do
        local root = Root.Get(player.Character)
        if root and (root.Position - position).Magnitude <= range then
            remote:FireClient(player, name, position)
        end
    end
end

function WorldAudio.Emit(name, socket)
    if not remote or not Cues.Shot(name) or not socket.Parent then return end
    local position = if socket:IsA("Bone") then socket.TransformedWorldCFrame.Position else socket.WorldPosition
    WorldAudio.EmitAt(name, position)
end

function WorldAudio.SetFireSource(socket, active)
    if not Cues.HasLoops() then return end
    if active then CollectionService:AddTag(socket, Cues.FireSourceTag)
    else CollectionService:RemoveTag(socket, Cues.FireSourceTag) end
end

return table.freeze(WorldAudio)
