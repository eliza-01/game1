--!strict
-- Single presentation contract shared by world interactions, progress and toasts.
-- Studio previews live only in the local client; saved data comes from GameOptionsRegistry.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local InputMode = require(script.Parent.Parent:WaitForChild("UiInputMode"))
local Options = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("GameOptions"))
local Settings = {}
local changed = Instance.new("BindableEvent")
local previewProfile: {[string]: any}? = nil
local previewDevice: string? = nil

local function clone(value: any): any
    if type(value) ~= "table" then return value end
    local result = {}
    for key, entry in pairs(value) do result[key] = clone(entry) end
    return result
end

function Settings.RuntimeDevice(): string
    -- Studio touch emulation and small hybrid devices can report a
    -- connected keyboard. Follow the actual HUD layout, not that capability.
    return if InputMode.IsTouchLayout() then "mobile" else "desktop"
end

function Settings.ActiveDevice(): string
    return previewDevice or Settings.RuntimeDevice()
end

function Settings.Saved(device: string): {[string]: any}
    return clone(Options.UiPresentationSettings(device))
end

function Settings.Current(): {[string]: any}
    return if previewProfile then previewProfile else Options.UiPresentationSettings(Settings.ActiveDevice())
end

function Settings.Preview(device: string?, profile: {[string]: any}?)
    previewDevice = device
    previewProfile = if profile then clone(profile) else nil
    changed:Fire()
end

local runtimeDevice = Settings.RuntimeDevice()
InputMode.WatchLayout(function()
    local nextDevice=Settings.RuntimeDevice()
    if nextDevice==runtimeDevice then return end
    runtimeDevice=nextDevice
    if not previewDevice then changed:Fire() end
end)

Settings.Changed = changed.Event
return table.freeze(Settings)
