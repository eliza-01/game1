-- Shared gear art, with device-appropriate contrast only.
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local View = {}
function View.Decorate(button: TextButton, touch: boolean?)
    Icons.Apply(button, "Settings", if touch then Color3.fromRGB(235,239,243) else Color3.fromRGB(0,0,0))
end
return table.freeze(View)
