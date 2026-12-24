-- Optional one-shot owner cues from Sounds / Gameplay / Events / Upgrade.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Data = require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local progression = Data.progression or {}
local success = Data.cues[progression.upgrade_success or ""]
local failure = Data.cues[progression.upgrade_fail or ""]
local engine
local Sound = {}

function Sound.Warm()
    if not success and not failure then return end
    local ok, err = pcall(function()
        local shared = require(script.Parent:WaitForChild("SoundEngine"))
        local cues = {}
        if success then table.insert(cues, success) end
        if failure then table.insert(cues, failure) end
        shared.WarmCues(cues, shared.Priority.Interface)
        engine = shared
    end)
    if not ok then warn("[game1][sounds] upgrade cue startup: " .. tostring(err)) end
end

function Sound.Play(outcome)
    local cue = if outcome == "success" then success elseif outcome == "fail" then failure else nil
    if engine and cue then engine.PlayLocal(cue, "Interface", engine.Priority.Interface) end
end

return table.freeze(Sound)
