--!strict
-- Exactly one interaction surface, independent of how the server routed it.
local Players = game:GetService("Players")
local Modal = {}
local current: ScreenGui? = nil
local observers: {() -> ()} = {}
function Modal.IsOpen(): boolean
    return current~=nil
end

function Modal.OnChanged(listener: () -> ())
    table.insert(observers,listener)
end

local function changed()
    for _, listener in ipairs(observers) do listener() end
end

function Modal.Show(gui: ScreenGui)
    if current==gui then return end
    local previous=current
    current=gui
    gui.Destroying:Once(function()
        if current == gui then
            current=nil
            changed()
        end
    end)
    -- Replacing one surface with another must not briefly rearm the prompt.
    if previous then previous:Destroy() else changed() end
end

Players.LocalPlayer.CharacterRemoving:Connect(function()
    if current then current:Destroy() end
end)
return table.freeze(Modal)
