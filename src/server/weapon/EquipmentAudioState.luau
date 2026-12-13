-- Only successful authoritative equipment commits produce presentation events.
local Audio=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("audio")
local Data=require(Audio:WaitForChild("SoundEnvironmentData"))
local Transition=require(Audio:WaitForChild("EquipmentAudioTransition"))
local State={}
local enabled=next(Data.equipment or {})~=nil
function State.Commit(character,kind,slug,silent)
    if not enabled then return end
    local packet=Transition.Commit(character:GetAttribute(Transition.Attribute),kind,slug,silent)
    if packet then character:SetAttribute(Transition.Attribute,packet) end
end
return table.freeze(State)
