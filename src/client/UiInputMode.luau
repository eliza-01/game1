-- Layout form factor uses hardware/viewport class, never the latest input.
local Input = game:GetService("UserInputService")
local Gui = game:GetService("GuiService")
local Mode = {}

function Mode.IsTouchLayout()
    -- A Studio phone/tablet can still report a desktop keyboard and mouse.
    -- A touch-capable desktop-class screen with a mouse keeps the desktop HUD.
    return Input.TouchEnabled and (not Input.MouseEnabled or Gui.ViewportDisplaySize==Enum.DisplaySize.Small)
end

function Mode.WatchLayout(callback)
    local connections={
        Input:GetPropertyChangedSignal("TouchEnabled"):Connect(callback),
        Input:GetPropertyChangedSignal("MouseEnabled"):Connect(callback),
        Gui:GetPropertyChangedSignal("ViewportDisplaySize"):Connect(callback),
    }
    return {Disconnect=function()
        for _, connection in ipairs(connections) do connection:Disconnect() end
    end}
end

return table.freeze(Mode)
