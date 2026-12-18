-- Independent authored tutorial packages. One valid purchase per tool.
local RS = game:GetService("ReplicatedStorage")
local Kind = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("OwnershipKind"))
local Plan = {}

local function count(n)
    return type(n) == "number" and n % 1 == 0 and n >= 1 and n <= 1000000
end

function Plan.Binds(catalog, definitionId, shopId)
    local roleId = catalog.assignments and catalog.assignments[definitionId]
    local role = roleId and catalog.roles[roleId]
    local dialog = role and catalog.dialogs[role.dialog]
    for _, action in ipairs(dialog and (dialog.actions or role.actions) or {}) do
        if type(action) == "table" and action.type == "open_shop" and action.shopId == shopId then return true end
    end
    return false
end

local function keyFor(questId, slug)
    if type(slug) ~= "string" or not slug:match("^[a-z0-9][a-z0-9_]*$") or slug:find("__", 1, true) then return nil end
    if not questId:match("^[a-z0-9][a-z0-9_]*$") then return nil end
    local key = questId .. "__" .. slug
    return if #key <= 64 then key else nil
end

-- Packages and IDs are separate: an already accepted package can complete
-- even if its recipe was edited or retired after the grant.
function Plan.BudgetKey(questId)
    return keyFor(questId, "material_budget")
end

function Plan.Keys(questId, quest)
    local rule = quest and quest.purchase
    if type(rule) ~= "table" or type(rule.toolSlugs) ~= "table" or #rule.toolSlugs == 0
        or #rule.toolSlugs > 16 or type(questId) ~= "string" then return nil end
    local entries, seen = {}, {}
    for _, slug in ipairs(rule.toolSlugs) do
        local key = keyFor(questId, slug)
        if not key or seen[slug] or slug == "material_budget" then return nil end
        entries[#entries+1] = {slug = slug, key = key}
        seen[slug] = true
    end
    return entries
end

local function stackAmounts(items, recipe, allowsCurrency)
    if type(recipe) ~= "table" or type(recipe.product) ~= "table" or recipe.product.count ~= 1 or recipe.stock ~= nil
        or type(recipe.ingredients) ~= "table" or #recipe.ingredients == 0 then return nil end
    local amounts = {}
    for _, entry in ipairs(recipe.ingredients) do
        local item = type(entry) == "table" and entry.wallet == nil and type(entry.slug) == "string" and items.GetBySlug(entry.slug)
        if not Kind.IsStack(item) or item.retired or (item.kind == "currency" and not allowsCurrency)
            or not count(entry.count) then return nil end
        local sum = (amounts[item.id] or 0) + entry.count
        if not count(sum) then return nil end
        amounts[item.id] = sum
    end
    return amounts
end

function Plan.Resolve(catalog, items, questId, sessionGoldItemId)
    local quest = catalog.quests and catalog.quests[questId]
    local keys = Plan.Keys(questId, quest)
    if not keys then return nil, "quest_navigation_only" end
    local shopId, target = quest.purchase.shopId, quest.targetNpcId
    local rewardGold = quest.purchase.rewardGold
    if rewardGold ~= nil and not count(rewardGold) then return nil, "quest_invalid_gold" end
    if type(shopId) ~= "string" or type(target) ~= "string" then return nil, "quest_invalid_purchase" end
    local shop = catalog.shops and catalog.shops[shopId]
    if not shop or type(shop.title) ~= "string" or not shop.title:find("%S") then return nil, "quest_no_shop" end
    if not Plan.Binds(catalog, target, shopId) then return nil, "quest_shop_not_at_target" end
    local offers = {}
    for _, page in ipairs(shop.pages or {}) do
        for _, recipe in ipairs(page.recipes or {}) do
            local slug = type(recipe.product) == "table" and recipe.product.slug
            if type(slug) == "string" then offers[slug] = if offers[slug] ~= nil then false else recipe end
        end
    end
    local budget, remaining
    if quest.purchase.materialBudget ~= nil then
        local authored = quest.purchase.materialBudget
        if type(authored) ~= "table" or next(authored) == nil then return nil, "quest_invalid_budget" end
        local amounts, history = {}, {}
        for slug, quantity in pairs(authored) do
            local item = type(slug) == "string" and items.GetBySlug(slug)
            if not Kind.IsStack(item) or item.retired or (item.kind == "currency" and not sessionGoldItemId)
                or not count(quantity) then
                return nil, "quest_invalid_budget"
            end
            amounts[item.id] = quantity
        end
        for _, entry in ipairs(keys) do table.insert(history, entry.key) end
        budget = {key = Plan.BudgetKey(questId), history = history, materials = amounts}
        if not budget.key then return nil, "quest_invalid_budget" end
        remaining = table.clone(amounts)
        -- The balance reward has its own existing receipt. Count it toward what Ron can
        -- fund, but never include it in the material grant or issue it a second time.
        if sessionGoldItemId and rewardGold then
            if remaining[sessionGoldItemId] then return nil, "quest_invalid_budget" end
            remaining[sessionGoldItemId] = rewardGold
        end
    end
    local packages = {}
    for _, entry in ipairs(keys) do
        local item = items.GetBySlug(entry.slug)
        if not item or item.retired or item.kind ~= "tool" then continue end
        local amounts = stackAmounts(items, offers[entry.slug], budget ~= nil and sessionGoldItemId ~= nil)
        if amounts and remaining then
            for id, quantity in pairs(amounts) do
                if quantity > (remaining[id] or 0) then amounts = nil; break end
            end
        end
        if amounts then
            if remaining then
                for id, quantity in pairs(amounts) do remaining[id] -= quantity end
            end
            table.insert(packages, {slug = entry.slug, key = entry.key, materials = amounts})
        end
    end
    return {shopId = shopId, targetNpcId = target, packages = packages, rewardGold = rewardGold, budget = budget}
end

return table.freeze(Plan)
