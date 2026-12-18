-- Session ownership and live HP are changed synchronously on the server.
local Use = {}

function Use.Resolve(item)
    local effect = item and item.kind == "material" and not item.retired and item.use
    if type(effect) ~= "table" or effect.effect ~= "restore_hp"
        or type(effect.amount) ~= "number" or effect.amount < 1 or effect.amount > 10000
        or effect.amount % 1 ~= 0 then return nil end
    return effect.amount
end

function Use.Apply(item, character, healing, take)
    local amount = Use.Resolve(item)
    if not amount then return false, "item_unusable" end
    if healing.PreviewRestore(character, amount) <= 0 then return false, "health_does_not_need_restore" end
    local consumed, reason = take()
    if not consumed then return false, reason end
    healing.Restore(character, amount)
    return true
end

return table.freeze(Use)
