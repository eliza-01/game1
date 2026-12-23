--!strict
-- Grade is independent of rarity and upgrade rank. Only S and above have plus grades; the requirement is unchanged.
local Grade = {}
local names = {"Newbie", "D", "C", "B", "A", "S", "SS", "SSS"}
local colors = {"#9B9B9B", "#A7B9A3", "#69B67B", "#54B6B1", "#6B9DDF", "#9880D9", "#C18ADB", "#E8BA4E"}
function Grade.ForLevel(level: number): (string, number)
    local band = math.clamp(math.floor(level / 10) + 1, 1, #names)
    local plus = band >= 6 and level % 10 >= 5
    local name = names[band] .. (if plus then "+" else "")
    return name, math.max(1, (band - 1) * 10)
end
function Grade.Color(level: number): Color3
    -- Grade colors follow the same ten-level grade bands.
    local index = math.clamp(math.floor(level / 10) + 1, 1, #colors)
    return Color3.fromHex(colors[index])
end
return table.freeze(Grade)
