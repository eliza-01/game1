-- Attach-time Character component definitions; no cloud reads or frame work.
local Definitions = require(script.Parent:WaitForChild("HitboxAssetDefinitions"))
local Binding = require(script.Parent:WaitForChild("HitboxBinding"))
local Merge = require(script.Parent:WaitForChild("HitboxComponentMerge"))
local Components = {}
local warned, accepted = {}, {}
local function key(single)
    return "component|" .. Binding.AssetKey(single)
end

function Components.Lookup(binding)
    local archetype = binding.entity:GetAttribute("CharacterArchetype")
    if not archetype then return nil end
    local definitions = {}
    for index = 1, #binding.records do
        local single = Definitions.ComponentBinding(binding, index)
        local componentKey = key(single)
        local definition, reason = Definitions.LookupComponent(single, componentKey)
        if not definition then
            if not warned[componentKey] then
                warned[componentKey] = true
                warn("[game1][hitbox-components] " .. tostring(reason) .. ": " .. single.records[1].path)
            end
            return nil, tostring(reason) .. ": " .. single.records[1].path -- atomic all-or-nothing
        end
        table.insert(definitions, definition)
    end
    local merged = Merge.Components(binding, definitions)
    local assemblyKey = Binding.AssetKey(binding)
    if not accepted[assemblyKey] then
        accepted[assemblyKey] = true
        print(("[game1][hitbox-components] accepted %s · %d components · %d boxes"):format(archetype, #definitions,
            #merged.bodyBoxes + (if merged.headBox then 1 else 0)))
    end
    return merged
end

return table.freeze(Components)
