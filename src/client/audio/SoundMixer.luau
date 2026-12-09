-- Local SoundGroups: master and channel gains are multiplied exactly once.
local SoundService=game:GetService("SoundService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Defaults=require(Shared:WaitForChild("audio"):WaitForChild("SoundMixerData"))
local Mixer={}
local gains=table.clone(Defaults)
local groups={}
function Mixer.Group(channel)
    assert(channel~="Master" and gains[channel]~=nil,"unknown audio channel: "..tostring(channel))
    if not groups[channel] then
        local group=Instance.new("SoundGroup")
        group.Name="Game1Audio_"..channel
        group.Volume=gains.Master*gains[channel]
        group.Parent=SoundService
        groups[channel]=group
    end
    return groups[channel]
end
function Mixer.SetGain(channel, value)
    assert(gains[channel]~=nil and type(value)=="number" and value>=0 and value<=1,"invalid audio gain")
    gains[channel]=value
    for name, group in pairs(groups) do
        if channel=="Master" or name==channel then group.Volume=gains.Master*gains[name] end
    end
end
function Mixer.GetGain(channel) return gains[channel] end
return table.freeze(Mixer)
