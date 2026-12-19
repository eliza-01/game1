--!strict
local Formatter = {}
-- Asset labels may end in the variant suffix of their canonical model
-- key (guard_02). Never run this on a placed name, a role name or a title.
function Formatter.Format(text: string, assetKey: string): string
    local variant = assetKey:match("_(%d+)$")
    if not variant then return text end
    local base, ending = text:match("^(.-)(%d+)%s*$")
    if not ending or tonumber(ending) ~= tonumber(variant) then return text end
    local clean = base:gsub("[%s_%-]+$", "")
    return if clean:find("%S") then clean else text
end

function Formatter.FromAssetKey(assetKey: string): string
    local slug = assetKey:gsub("^actors%.","")
    local text = Formatter.Format(slug,assetKey):gsub("_"," ")
    return (text:gsub("(%a)([%w']*)", function(first,tail)
        return first:upper() .. tail:lower()
    end))
end
return table.freeze(Formatter)
