-- Server-only sequence shared by event producers and causal eligibility checks.
local sequence = 0
return table.freeze({Next = function()
    sequence += 1
    return sequence
end})
