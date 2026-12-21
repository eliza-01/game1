-- Standalone Lua API double for table.freeze; execute actual generated registry and resolver.
table.freeze = function(t) return t end
local resolver = dofile(arg[1])
local registry = dofile(arg[2])
local byType = {melee = {}, ranged = {}}
for _, row in ipairs(registry.monsters) do byType[row.type][row.level] = row end
local function baseAt(level, kind) return byType[kind][level] end
local offsets, curve = registry.monsterRarityOffsets, registry.monsterRarityCurve
local fields = {"hp", "damage", "critChance", "xp", "gold"}
local count = 0
for _, row in ipairs(registry.monsters) do
    for tier, offset in pairs(offsets) do
        local result = resolver.Resolve(row, tier, baseAt, offsets, curve)
        local effective = row.level + offset
        local expected = effective <= curve.baseLevelCap and baseAt(effective, row.type)
            or curve.extension[row.type][effective - curve.baseLevelCap]
        assert(result.effectiveLevel == effective)
        for _, field in ipairs(fields) do assert(result[field] == expected[field], row.id .. " " .. tier .. " " .. field) end
        assert(result.id == nil and result.type == nil and result.attackSpeed == nil and result.nameEn == nil)
        assert(result.level == nil and result.aggroRadiusStuds == nil and result.attackRange == nil)
        count = count + 1
    end
end
assert(count == 420)
local first = registry.monsters[1]
assert(resolver.Resolve(first, nil, baseAt, offsets, curve).hp == first.hp)
assert(not pcall(resolver.Resolve, first, "unknown", baseAt, offsets, curve))
assert(not pcall(resolver.Resolve, first, "hard", baseAt, offsets, curve))
assert(not pcall(resolver.Resolve, {id="bad", level=1, type="melee"}, "uncommon", baseAt, offsets, curve))
assert(not pcall(resolver.Resolve, {id="bad", level=36, type="melee"}, "hero", baseAt, offsets, curve))
assert(not pcall(resolver.Resolve, {id="bad", level=1, type="unknown"}, "origin", baseAt, offsets, curve))
for _, row in ipairs(registry.resolvedSkilledMonsters) do
    assert(resolver.Resolve(row, "origin", baseAt, offsets, curve).damage == row.damage)
    assert(not pcall(resolver.Resolve, row, "uncommon", baseAt, offsets, curve))
end
print("420 combinations PASS")
