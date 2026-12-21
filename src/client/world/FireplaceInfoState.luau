--!strict
-- The same replicated rule controls the status pane and its local F toggle.
local State = {}

function State.HasContent(socket: Attachment): boolean
    local fuel = socket:GetAttribute("Game1FireplaceFuelState")
    if fuel == "fire" or fuel == "firewood" or fuel == "embers" then return true end
    return socket:GetAttribute("Game1FireplacePotPresent") == true
end

function State.HasColdCooking(socket: Attachment): boolean
    local fuel = socket:GetAttribute("Game1FireplaceFuelState")
    return (fuel == "empty" or fuel == "embers") and socket:GetAttribute("Game1FireplacePotPresent") == true
end

return table.freeze(State)
