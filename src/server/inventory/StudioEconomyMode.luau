--!strict
-- The PG test bridge remains Studio-only. Local ownership has no persistence.
local RunService = game:GetService("RunService")
local Storage = game:GetService("ServerStorage")
type Owner = {characterId: string, accountId: number}
local owners: {[Model]: Owner} = setmetatable({}, {__mode = "k"}) :: any
local studio = RunService:IsStudio()
local enabled = studio and Storage:GetAttribute("Game1StudioOwnedInventory") == true
local sessionOptIn = false
local sessionGoldItemId: number? = nil
if not enabled then
    local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    local options = require(shared:WaitForChild("GameOptions"))
    if options.CharacterCreationSettings().enabled ~= true then
        local catalog = require(shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
        local gold = catalog.Get(61)
        -- Reuse the existing session mode when the canonical Gold template is ready.
        -- Roster saves and Studio PG are different authorities and never enter this branch.
        if gold and gold.id == 61 and gold.slug == "gold" and gold.kind == "currency" and gold.subtype == "stack"
            and gold.retired ~= true and type(gold.maxStack) == "number" and gold.maxStack >= 1 then
            sessionGoldItemId = gold.id
        end
        sessionOptIn = not studio and Storage:GetAttribute("Game1SessionOwnedInventory") == true
    end
end
local Mode = {
    Enabled = enabled,
    SessionOwned = not enabled and (studio or sessionOptIn or sessionGoldItemId ~= nil),
    SessionGoldItemId = sessionGoldItemId,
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
