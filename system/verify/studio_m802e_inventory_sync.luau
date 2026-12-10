-- Edit Command Bar after Rojo full reconnect. Read-only, no Place mutations.
assert(not game:GetService("RunService"):IsRunning(), "Stop Play first")
local expected = {
    {game:GetService("ReplicatedStorage"), "Game1Shared", "inventory", "DevInventoryConfig"},
    {game:GetService("ServerScriptService"), "Game1Server", "inventory", "DevInventorySession"},
    {game:GetService("StarterPlayer"), "StarterPlayerScripts", "Game1Client", "inventory", "DevInventoryController"},
    {game:GetService("StarterPlayer"), "StarterPlayerScripts", "Game1Client", "inventory", "DevInventoryView"},
    {game:GetService("StarterPlayer"), "StarterPlayerScripts", "Game1Client", "inventory", "HotbarBindings"},
}
local passed = 0
for _, row in ipairs(expected) do
    local current = row[1]
    local names = {current.Name}
    for i = 2, #row do
        table.insert(names, row[i])
        current = current and current:FindFirstChild(row[i])
    end
    local ok = current ~= nil and current:IsA("ModuleScript")
    if ok then passed += 1 end
    print("[M802e]", ok and "OK" or "MISSING", table.concat(names, "."))
end
print(("[M802e] inventory modules: %d/%d"):format(passed, #expected))
assert(passed == #expected, "Incomplete Rojo sync; do not start Play or publish this Place")
