-- Client/session preference only; never alters server gameplay or Roblox quality.
local State = {}
local changed = Instance.new("BindableEvent")
local quality = "High"
State.Changed = changed.Event
function State.Vfx() return quality end
function State.SetVfx(value)
    assert(value == "Low" or value == "High", "Invalid VFX quality")
    if quality == value then return end
    quality = value
    changed:Fire(value)
end
return table.freeze(State)
