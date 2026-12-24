-- One quantity presentation policy for inventory, shortcuts and item details.
local Catalog=require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("items"):WaitForChild("ItemCatalog"))
local Quantity={}
function Quantity.VisibleCount(row): number?
    if not row or not row.itemId or type(row.quantity)~="number" then return nil end
    local template=Catalog.Get(row.itemId)
    if template and template.maxStack==1 then return nil end
    return row.quantity
end
return table.freeze(Quantity)
