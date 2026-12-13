-- Run in CLIENT Command Bar during Play, not server. Checks the native groups,
-- not Roblox moderation, acoustic distance, or the actual device speaker.
local player=game:GetService("Players").LocalPlayer
assert(player,"M796 requires Client Command Bar during Play")
local root=player:WaitForChild("PlayerScripts"):WaitForChild("Game1Client"):WaitForChild("audio")
local Mixer=require(root:WaitForChild("SoundMixer"))
local defaults=require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("audio"):WaitForChild("SoundMixerData"))
local function equal(a,b) return math.abs(a-b)<0.0001 end
for channel,value in pairs(defaults) do
    assert(equal(Mixer.GetGain(channel),value),"Mixer gain differs from authored default: "..channel)
    if channel~="Master" and channel:sub(1,6)~="Event_" then
        local group=Mixer.Group(channel)
        assert(group:IsA("SoundGroup") and group.Parent==game:GetService("SoundService"))
        assert(equal(group.Volume,defaults.Master*value),"Wrong native group volume: "..channel)
        assert(Mixer.Group(channel)==group,"Duplicate SoundGroup: "..channel)
    end
end
local ok,err=pcall(function()
    Mixer.SetGain("Master",0.5);Mixer.SetGain("Combat",0.4)
    assert(equal(Mixer.Group("Combat").Volume,0.2))
    assert(equal(Mixer.Group("Characters").Volume,0.5*defaults.Characters))
    Mixer.SetGain("Event_hit",0.25)
    assert(equal(Mixer.Group("Combat","hit").Volume,0.05))
    assert(equal(Mixer.Group("Combat").Volume,0.2))
    Mixer.SetGain("Event_equip",0.3);Mixer.SetGain("Event_unequip",0.7)
    assert(equal(Mixer.Group("Characters","equip").Volume,0.5*defaults.Characters*0.3))
    assert(equal(Mixer.Group("Characters","unequip").Volume,0.5*defaults.Characters*0.7))
    Mixer.SetGain("Master",0)
    assert(equal(Mixer.Group("Combat").Volume,0))
end)
Mixer.SetGain("Event_equip",defaults.Event_equip);Mixer.SetGain("Event_unequip",defaults.Event_unequip)
Mixer.SetGain("Event_hit",defaults.Event_hit);Mixer.SetGain("Combat",defaults.Combat);Mixer.SetGain("Master",defaults.Master)
assert(ok,err)
print("[M796] PASS: native SoundGroups, authored gains, master/channel product and restore")
