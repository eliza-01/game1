-- Run in Studio EDIT Command Bar. No deletion, no generic script scan.
assert(not game:GetService("RunService"):IsRunning(), "Stop Play first")
workspace:SetAttribute("Game1MonsterNavTrace", nil)
workspace:SetAttribute("Game1MonsterNavRouteTrace", nil)
workspace:SetAttribute("Game1MonsterNavTraceFilter", nil)
local matches = {}
for _, child in game:GetService("ServerScriptService"):GetChildren() do
    if child.Name == "Script" and child:IsA("Script") then
        table.insert(matches, child)
    end
end
if #matches == 0 then
    print("[M797b] no ServerScriptService.Script found")
elseif #matches == 1 then
    local suspect = matches[1]
    local line8 = string.split(suspect.Source, "\n")[8] or ""
    if string.find(line8, "CreateToolbar", 1, true) and string.find(suspect.Source, "plugin", 1, true) then
        suspect.Disabled = true
        print("[M797b] disabled misplaced toolbar script:", suspect:GetFullName())
    else
        game:GetService("Selection"):Set({suspect})
        print("[M797b] source does not match reported line 8; unchanged. Inspect selected script:", line8)
    end
else
    game:GetService("Selection"):Set(matches)
    print("[M797b] ambiguous Script names; unchanged, inspect selection")
end
print("[M797b] saved MONNAV flags cleared; save Place after review")
