-- Monster basic attack timing. One stat-defined cycle includes windup delay,
-- authored animation and, for ranged attacks, a bounded retreat window.
local CharacterCadence = require(script.Parent:WaitForChild("CharacterAttackCadence"))
local Cadence = {}
local function finite(value, fallback)
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end
function Cadence.Resolve(attackSpeed, multiplier, delayMs, ranged)
    local base = CharacterCadence.NormalizeAttackSpeed(attackSpeed)
    local speed = CharacterCadence.NormalizeAttackSpeed(base * math.max(0, finite(multiplier, 1)))
    local cycle = CharacterCadence.DurationForStat(speed)
    local delay = math.min(math.clamp(finite(delayMs, 300), 0, 5000) / 1000, cycle * 0.5)
    local remaining = cycle - delay
    local retreat = if ranged then math.min(0.4, remaining * 0.25) else 0
    return {cycle = cycle, delay = delay, attack = remaining - retreat, remaining = remaining, retreat = retreat, attackSpeed = speed}
end
return table.freeze(Cadence)
