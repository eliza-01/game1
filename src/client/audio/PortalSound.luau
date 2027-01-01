-- One owner-only cue for a committed village portal traversal. The existing
-- reliable world transfer notification carries the reason; no new remotes.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Data = require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local Heading = require(Shared:WaitForChild("character"):WaitForChild("CharacterCameraHeading"))
local cue = Data.cues[(Data.progression and Data.progression.portal) or ""]
local Sound = {}
local started = false

function Sound.Start()
    if started or not cue then return end
    started = true
    local Engine = require(script.Parent:WaitForChild("SoundEngine"))
    Engine.WarmCues({cue}, Engine.Priority.Interface)
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 30)
        local event = remotes and remotes:WaitForChild(Heading.RemoteName, 30)
        if not event or not event:IsA("RemoteEvent") then return end
        event.OnClientEvent:Connect(function(character, _, reason)
            if character and character == Players.LocalPlayer.Character and reason == "portal" then
                Engine.PlayLocal(cue, "Interface", Engine.Priority.Interface)
            end
        end)
    end)
end

return table.freeze(Sound)
