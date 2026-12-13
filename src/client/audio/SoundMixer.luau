-- Local SoundGroups: original bus and independent event trim are multiplied once.
local SoundService=game:GetService("SoundService")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Defaults=require(Shared:WaitForChild("audio"):WaitForChild("SoundMixerData"))
local Mixer={}
local gains=table.clone(Defaults)
local groups={}
local function volume(bus, detail)
    return gains.Master*gains[bus]*(detail and gains[detail] or 1)
end
function Mixer.Group(channel, event)
    assert(channel~="Master" and gains[channel]~=nil and channel:sub(1,6)~="Event_","unknown audio bus: "..tostring(channel))
    local detail=type(event)=="string" and "Event_"..event or nil
    if detail and gains[detail]==nil then detail=nil end
    local key=detail and channel.."_"..detail or channel
    local record=groups[key]
    if not record then
        local group=Instance.new("SoundGroup")
        group.Name="Game1Audio_"..key
        group.Volume=volume(channel,detail)
        group.Parent=SoundService
        record={group=group,bus=channel,detail=detail}
        groups[key]=record
    end
    return record.group
end
function Mixer.SetGain(channel, value)
    assert(gains[channel]~=nil and type(value)=="number" and value>=0 and value<=1,"invalid audio gain")
    gains[channel]=value
    for _,record in pairs(groups) do
        if channel=="Master" or record.bus==channel or record.detail==channel then
            record.group.Volume=volume(record.bus,record.detail)
        end
    end
end
function Mixer.GetGain(channel) return gains[channel] end
return table.freeze(Mixer)
