-- Optional owner-only level-up cue, sourced from Sounds / Gameplay / Events.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Data = require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local cue = Data.cues[(Data.progression and Data.progression.level_up) or ""]
local engine

local Sound = {}

function Sound.Warm()
    if not cue then return end
    local ok, failure = pcall(function()
        local shared = require(script.Parent:WaitForChild("SoundEngine"))
        shared.WarmCues({cue}, shared.Priority.Interface)
        engine = shared
    end)
    if not ok then warn("[game1][sounds] level-up cue startup: " .. tostring(failure)) end
end

function Sound.Play()
    if engine then engine.PlayLocal(cue, "Interface", engine.Priority.Interface) end
end

return table.freeze(Sound)
