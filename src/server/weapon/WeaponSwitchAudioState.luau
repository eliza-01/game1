-- One atomic presentation state after authoritative equipment commit. No
-- remote or observation of intermediate weapon models / attributes.
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Data=require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local State={}
local ATTRIBUTE="Game1WeaponAudioState"
local enabled=next(Data.weaponSwitch or {})~=nil
function State.Commit(character,kind,slug,silent)
    if not enabled then return end
    if slug=="" or kind=="" then kind="hands";slug="" end
    local identity=kind.."|"..slug
    local previous=character:GetAttribute(ATTRIBUTE)
    if type(previous)=="string" and previous:sub(3)==identity then return end
    -- Initial loadout, failure cleanup and rollback are baselines, not cues.
    character:SetAttribute(ATTRIBUTE,((silent or previous==nil) and "s|" or "p|")..identity)
end
return table.freeze(State)
