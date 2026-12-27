-- A template's persisted shape decides how it is owned; no currency names are special.
local Ownership = {}
function Ownership.IsStack(item)
    return type(item) == "table" and (item.kind == "material"
        or (item.kind == "currency" and item.subtype == "stack"))
end
function Ownership.IsUnique(item)
    return type(item) == "table" and (item.kind == "weapon" or item.kind == "tool" or item.kind == "armor")
end
return table.freeze(Ownership)
