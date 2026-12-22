-- Server-only loot: validate the entire authored table and roll once.
-- The kill receipt owner routes the resulting items to the correct inventory authority.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local Kind = require(Shared:WaitForChild("items"):WaitForChild("OwnershipKind"))
local rng = Random.new()
local Loot = {}
local function integer(x)
    return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge and x == math.floor(x)
end

function Loot.Roll(profileId, random)
    random = random or rng
    local rows = Balance.MonsterLoot(profileId)
    if type(rows) ~= "table" then return nil, "invalid_loot_table" end
    local seen = {}
    -- Validate every row before drawing: a retired item cannot yield a partial table.
    for _, row in ipairs(rows) do
        if type(row) ~= "table" or not integer(row.itemId) or row.itemId < 1
            or seen[row.itemId] or not integer(row.min) or not integer(row.max)
            or row.min < 1 or row.max < row.min or row.max > 9999
            or type(row.chancePct) ~= "number" or row.chancePct ~= row.chancePct
            or row.chancePct < 0 or row.chancePct > 100 then return nil, "invalid_loot_table" end
        local item = Catalog.Get(row.itemId)
        if not item or item.retired == true or not (Kind.IsStack(item) or Kind.IsUnique(item)) then
            return nil, "invalid_loot_item"
        end
        seen[row.itemId] = true
    end
    local awards = {}
    for _, row in ipairs(rows) do
        local chance = row.chancePct
        if chance > 0 and (chance == 100 or random:NextNumber(0, 100) < chance) then
            awards[row.itemId] = if row.min == row.max then row.min else random:NextInteger(row.min, row.max)
        end
    end
    return awards
end

return table.freeze(Loot)
