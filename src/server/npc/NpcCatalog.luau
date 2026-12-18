--!strict
-- The immutable authored snapshot is shared by role and shop consumers.
local HttpService = game:GetService("HttpService")
local data = HttpService:JSONDecode((script.Parent.Parent:WaitForChild("QuestDialogData") :: StringValue).Value)
assert(data.schemaVersion == 2, "Unsupported quests and dialogs catalog")
return table.freeze(data)
