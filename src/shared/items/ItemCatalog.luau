-- Generated from assets/manifests/items.json. Do not edit.
local HttpService = game:GetService("HttpService")
local rows = HttpService:JSONDecode([=[[{"id":1,"slug":"wood","name":"Wood","description":"A basic material used in crafting and construction.","kind":"material","subtype":"raw","iconKey":"wood","weightGrams":100,"referencePrice":1,"maxStack":9999,"permissions":{"tradeable":true,"droppable":true,"destroyable":true,"sellable":true,"depositable":true}},{"id":2,"slug":"planks","name":"Planks","description":"Processed wood used in crafting and construction.","kind":"material","subtype":"processed","iconKey":"planks","weightGrams":100,"referencePrice":1,"maxStack":9999,"permissions":{"tradeable":true,"droppable":true,"destroyable":true,"sellable":true,"depositable":true}},{"id":3,"slug":"iron_ore","name":"Iron Ore","description":"Raw ore used to make steel.","kind":"material","subtype":"raw","iconKey":"iron_ore","weightGrams":100,"referencePrice":1,"maxStack":9999,"permissions":{"tradeable":true,"droppable":true,"destroyable":true,"sellable":true,"depositable":true}},{"id":4,"slug":"steel","name":"Steel","description":"Processed metal used to craft tools and weapons.","kind":"material","subtype":"processed","iconKey":"steel","weightGrams":100,"referencePrice":1,"maxStack":9999,"permissions":{"tradeable":true,"droppable":true,"destroyable":true,"sellable":true,"depositable":true}}]]=])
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
