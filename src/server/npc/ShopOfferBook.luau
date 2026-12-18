-- Compile one authored multisell for the customer view and authoritative checkout.
local RS = game:GetService("ReplicatedStorage")
local Kind = require(RS:WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("OwnershipKind"))
local Offers = {}
local function integer(value)
    return type(value) == "number" and value >= 1 and value <= 1000000 and value % 1 == 0
end

local function resolve(entry, catalog)
    if type(entry) ~= "table" or type(entry.slug) ~= "string" or not integer(entry.count) then
        return nil, "invalid_offer"
    end
    local item = catalog.GetBySlug(entry.slug)
    if not item or item.retired then return nil, "unpublished_offer" end
    if not Kind.IsStack(item) and not Kind.IsUnique(item) then return nil, "unsupported_offer" end
    return item, nil
end

function Offers.Build(shop, catalog, backend)
    local pages, records = {}, {}
    for pageIndex, page in ipairs(shop.pages or {}) do
        local view = table.clone(page)
        view.recipes = {}
        for index, recipe in ipairs(page.recipes or {}) do
            local row = table.clone(recipe)
            local key = tostring(pageIndex) .. ":" .. tostring(index)
            local output, reason = resolve(recipe.product, catalog)
            local take, needed = {}, {}
            if recipe.stock ~= nil then reason = reason or "unsupported_offer" end
            local ingredients = recipe.ingredients
            if type(ingredients) ~= "table" or #ingredients == 0 then reason = reason or "invalid_offer"
            else
                for _, ingredient in ipairs(ingredients) do
                    local item, problem = resolve(ingredient, catalog)
                    if problem then reason = reason or problem
                    else
                        local count = (take[item.id] or 0) + ingredient.count
                        if not integer(count) then reason = reason or "invalid_offer" end
                        take[item.id] = count
                        if Kind.IsUnique(item) then needed.uniqueDebit = true
                        elseif item.kind == "currency" then needed.currency = true end
                    end
                end
            end
            if output then
                if Kind.IsUnique(output) then
                    needed.uniqueCredit = true
                elseif output.kind == "currency" then needed.currency = true end
            end
            if not reason and not backend.writable then reason = "ownership_read_only" end
            if not reason and (needed.uniqueDebit and not backend.uniqueDebit
                    or needed.uniqueCredit and not backend.uniqueCredit or needed.currency and not backend.currency) then
                reason = "unsupported_offer"
            end
            row.offerKey, row.unavailable = key, reason
            view.recipes[index] = row
            records[key] = if reason then {error = reason}
                else {take = table.freeze(take), give = table.freeze({[output.id] = recipe.product.count})}
        end
        pages[pageIndex] = view
    end
    return pages, records
end

return table.freeze(Offers)
