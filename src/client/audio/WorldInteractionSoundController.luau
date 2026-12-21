-- One-shot playback is driven only by the server's committed world action.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Cues = require(Shared:WaitForChild("audio"):WaitForChild("WorldInteractionCues"))
local Engine = require(script.Parent:WaitForChild("SoundEngine"))
local Controller = {}
local started = false

function Controller.Start()
    if started or not (Cues.HasShots() or Cues.HasLoops()) then return end
    started = true
    if Cues.HasLoops() then
        require(script.Parent:WaitForChild("WorldInteractionLoops")).Start()
    end
    if not Cues.HasShots() then return end
    Engine.WarmCues(Cues.WarmShots(), Engine.Priority.Character)
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
        local event = remotes and remotes:WaitForChild(Cues.RemoteName, 15)
        if not event or not event:IsA("UnreliableRemoteEvent") then return end
        event.OnClientEvent:Connect(function(name, position)
            local shot = Cues.Shot(name)
            local camera = Workspace.CurrentCamera
            if shot and camera and typeof(position) == "Vector3" then
                local listener = camera.CFrame.Position
                if (position - listener).Magnitude < shot.radius then
                    Engine.PlaySpatial(position, shot.cue, "Objects", Engine.Priority.Character, listener)
                end
            end
        end)
    end)
end

return table.freeze(Controller)
