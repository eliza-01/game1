--!strict
-- Exactly one interaction surface, independent of how the server routed it.
local Players = game:GetService("Players")
local Modal = {}
local current: ScreenGui? = nil

function Modal.Show(gui: ScreenGui)
    if current then current:Destroy() end
    current = gui
    gui.Destroying:Once(function()
        if current == gui then current = nil end
    end)
end

Players.LocalPlayer.CharacterRemoving:Connect(function()
    if current then current:Destroy() end
end)
return table.freeze(Modal)
