-- Debug quivers never read, fill, or debit the normal inventory.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Rules = require(Shared:WaitForChild("combat"):WaitForChild("WeaponAmmo"))
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Store = {}
local bindings = setmetatable({}, {__mode = "k"})
local loadouts = setmetatable({}, {__mode = "k"})

function Store.New()
    return {remaining = Rules.TestStartingCount}
end

local function bind(player, character, kind, budget)
    bindings[character] = {player = player, kind = kind, budget = budget}
    character:SetAttribute(Rules.TestCountAttribute, budget.remaining)
end

function Store.BindGameplay(player, character, budget)
    bind(player, character, "gameplay", budget)
end

function Store.BindLoadout(player, character, refill)
    if refill then loadouts[player] = Store.New() end
    local budget = loadouts[player]
    if budget then bind(player, character, "loadout", budget) end
end

function Store.IsTest(player, character): boolean
    return player:GetAttribute("Game1GameplayTestActive") == true
        or character:GetAttribute("Game1GameplayTestOwner") ~= nil
        or character:GetAttribute("WeaponLoadoutSource") == "studio-test"
end

function Store.Use(player, character, amount: number, debit: boolean): (boolean, string?)
    local binding = bindings[character]
    if player.Parent ~= Players or player.Character ~= character or not binding or binding.player ~= player
        or not Access.ServerAllowed(player) then return false, Rules.Unavailable end
    if binding.kind == "gameplay" then
        if not Access.GameplayTestEnabled() or player:GetAttribute("Game1GameplayTestActive") ~= true
            or character:GetAttribute("Game1GameplayTestOwner") ~= player.UserId
            or character:GetAttribute("GameplayTestKind") ~= "player" then return false, Rules.Unavailable end
    elseif player:GetAttribute("Game1GameplayTestActive") == true
        or player:GetAttribute("Game1TestLoadoutActive") ~= true
        or character:GetAttribute("WeaponLoadoutSource") ~= "studio-test" then return false, Rules.Unavailable end
    local budget = binding.budget
    if budget.remaining < amount then return false, Rules.Empty end
    if debit then
        budget.remaining -= amount
        character:SetAttribute(Rules.TestCountAttribute, budget.remaining)
    end
    return true
end

return table.freeze(Store)
