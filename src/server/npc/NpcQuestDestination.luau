-- Legacy import facade. Quest ownership lives in QuestService.
local Quest = require(script.Parent:WaitForChild("QuestService"))
return table.freeze({Resolve = Quest.ResolveDestination})
