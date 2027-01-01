--!strict
-- Hex axial lattice: complete rings, no isolated tips or drifting tiles.
local Grid = {}
function Grid.Build(rings: number, radius: number, gap: number)
    local tiles = {}
    local pitch = radius + gap
    for q = -rings, rings do
        for r = math.max(-rings, -q-rings), math.min(rings, -q+rings) do
            local ring = math.max(math.abs(q), math.abs(r), math.abs(q+r))
            table.insert(tiles, {
                q = q, r = r, ring = ring,
                x = math.sqrt(3) * pitch * (q + r/2),
                y = 1.5 * pitch * r,
            })
        end
    end
    return tiles
end
return table.freeze(Grid)
