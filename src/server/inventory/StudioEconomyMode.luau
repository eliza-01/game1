--!strict
-- The PG test bridge remains Studio-only. Published ownership is independent of the creation UI.
local RunService = game:GetService("RunService")
local Storage = game:GetService("ServerStorage")
type Owner = {characterId: string, accountId: number}
local owners: {[Model]: Owner} = setmetatable({}, {__mode = "k"}) :: any
local studio = RunService:IsStudio()
local enabled = studio and Storage:GetAttribute("Game1StudioOwnedInventory") == true
local sessionOptIn = false
local rosterOwned = false
local sessionGoldItemId: number? = nil
if not enabled then
    local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    local options = require(shared:WaitForChild("GameOptions"))
    local catalog = require(shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
    local gold = catalog.Get(61)
    local creation = options.CharacterCreationSettings().enabled == true
    if gold and gold.id == 61 and gold.slug == "gold" and gold.kind == "currency" and gold.subtype == "stack"
        and gold.retired ~= true and type(gold.maxStack) == "number" and gold.maxStack >= 1 then
        sessionGoldItemId = gold.id
        rosterOwned = creation or not studio
    end
    sessionOptIn = not creation and not studio and Storage:GetAttribute("Game1SessionOwnedInventory") == true
end
local Mode = {
    Enabled = enabled,
    SessionOwned = not enabled and (studio or sessionOptIn or sessionGoldItemId ~= nil),
    SessionGoldItemId = sessionGoldItemId,
    RosterOwned = rosterOwned,
    Isolated = enabled and Storage:GetAttribute("Game1StudioEconomyIsolated") == true,
}

function Mode.Bind(character: Model, accountId: number, profileId: string?)
    if Mode.Enabled and accountId > 0 and profileId and profileId ~= "" then
        owners[character] = table.freeze({accountId = accountId, characterId = profileId})
    end
end

function Mode.Owner(character: Model?): Owner?
    return if character then owners[character] else nil
end

return table.freeze(Mode)
