--!strict
-- Exactly one interaction surface, independent of how the server routed it.
local Players = game:GetService("Players")
local Modal = {}
local current: ScreenGui? = nil
local blocking = false
local observers: {() -> ()} = {}
function Modal.IsOpen(): boolean
    return current~=nil and blocking
end

function Modal.OnChanged(listener: () -> ())
    table.insert(observers,listener)
end

local function changed()
    for _, listener in ipairs(observers) do listener() end
end

function Modal.Show(gui: ScreenGui, blocksWorld: boolean?)
    if current==gui then return end
    local previous=current
    local wasBlocking=blocking
    current=gui
    blocking=blocksWorld~=false
    gui.Destroying:Once(function()
        if current == gui then
            local notify=blocking
            current=nil
            blocking=false
            if notify then changed() end
        end
    end)
    -- Personal journals are passive, but still participate in the single-window lifecycle.
    -- Replacing a blocking interaction never briefly rearms the prompt.
    if previous then previous:Destroy() end
    if wasBlocking~=blocking then changed() end
end

Players.LocalPlayer.CharacterRemoving:Connect(function()
    if current then current:Destroy() end
end)
return table.freeze(Modal)
