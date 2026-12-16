-- Existing door API now delegates to the common rigid bone lifecycle.
-- DoorAssembly remains the authored group/lock state, never a moving visual Model.
local Hinges=require(script.Parent:WaitForChild("HouseHingeService"))
local Keys=require(script.Parent:WaitForChild("HouseKeys"))
local Doors={}
local NAME="door_01_hinge_socket"
function Doors.Ready(house) return Hinges.Ready(house,NAME) end
function Doors.Toggle(house, player)
    if not Keys.Has(player, house, "door") then return false, "Нужен ключ от дома" end
    return Hinges.Toggle(house,NAME)
end
function Doors.IsMoving(house) return Hinges.IsMoving(house,NAME) end
function Doors.Cleanup(house) Hinges.Cleanup(house) end
return table.freeze(Doors)
