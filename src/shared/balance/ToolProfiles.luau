--!strict
-- Non-combat profiles; never returned from Balance.Weapon.
local HttpService = game:GetService("HttpService")
local Grade = require(script.Parent:WaitForChild("EquipmentGrade"))
local data = HttpService:JSONDecode((script.Parent:WaitForChild("ToolProfileData") :: StringValue).Value)
assert(data.schemaVersion == 1, "Unsupported tool profile catalog")
local rows = {}
for _, profile in data.profiles do
    local grade, required = Grade.ForLevel(profile.level)
    rows[profile.id] = table.freeze({id=profile.id, type=profile.type, level=profile.level, grade=grade, requiredLevel=required})
end
return table.freeze({Get=function(id: string) return rows[id] end})
