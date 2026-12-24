--!strict
-- Generated from config/balance/equipment-grades.json.
-- Grade D begins at level 1; requirement remains the item's established level band.
local Grade = {}
local names = {"D", "D", "C", "B", "A", "S", "SS", "SSS"}
local colors = {"#A7B9A3", "#A7B9A3", "#69B67B", "#54B6B1", "#6B9DDF", "#9880D9", "#C18ADB", "#E8BA4E"}
local fish = {1, 2, 3, 4, 5, 6, 6, 6}
local function index(level: number): number
    return math.clamp(math.floor(level / 10) + 1, 1, #names)
end
function Grade.ForLevel(level: number): (string, number)
    local band = index(level)
    local plus = band >= 6 and level % 10 >= 5
    return names[band] .. (if plus then "+" else ""), math.max(1, (band - 1) * 10)
end
function Grade.Color(level: number): Color3
    return Color3.fromHex(colors[index(level)])
end
function Grade.MaxFishTier(level: number): number
    return fish[index(level)]
end
return table.freeze(Grade)
