-- Generated from assets/manifests/items.json. Do not edit.
local HttpService = game:GetService("HttpService")
local rows = HttpService:JSONDecode([=[[{"id":1,"slug":"wood","name":"Wood","description":"A basic material used in crafting and construction.","kind":"material","subtype":"raw","iconKey":"wood","weightGrams":100,"referencePrice":1,"maxStack":9999,"permissions":{"tradeable":true,"droppable":true,"destroyable":true,"sellable":true,"depositable":true}}]]=])
local byId, bySlug = {}, {}
for _, item in ipairs(rows) do
    table.freeze(item.permissions)
    table.freeze(item)
    byId[item.id] = item
    bySlug[item.slug] = item
end
table.freeze(rows)
return table.freeze({
    Get = function(id) return byId[id] end,
    GetBySlug = function(slug) return bySlug[slug] end,
    GetAll = function() return rows end,
})
