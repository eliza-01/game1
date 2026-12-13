local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Cues=require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("audio"):WaitForChild("CombatContactCues"))
local Engine=require(script.Parent:WaitForChild("SoundEngine"))
local Contact={}
local started=false
function Contact.Play(ref,position)
    local cue=Cues.Get(ref)
    if not cue or typeof(position)~="Vector3" then return false end
    return Engine.PlaySpatial(position,cue,"Combat",Engine.Priority.Combat)
end
function Contact.Start()
    if started or not Cues.HasContacts() then return end
    started=true
    Engine.WarmContacts(Cues.WarmCues())
    task.spawn(function()
        local folder=ReplicatedStorage:WaitForChild("Game1Remotes",20)
        local remote=folder and folder:WaitForChild("CombatContactAudio",20)
        if remote and remote:IsA("UnreliableRemoteEvent") then
            remote.OnClientEvent:Connect(Contact.Play)
        else warn("[game1][sounds] combat contact remote unavailable") end
    end)
end
return table.freeze(Contact)
