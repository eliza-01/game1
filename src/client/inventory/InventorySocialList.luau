-- Current and legacy atlas coordinates map to stable social animation slots.
local SocialList = {}
local entries = {
    {"bow", "bow", 0, 0}, {"clap", "clap", 128, 0},
    {"confused", "unaware", 256, 0}, {"dance", "dance", 384, 0},
    {"laugh", "laugh", 512, 0}, {"nod_yes", "yes", 640, 0},
    {"shake_no", "no", 0, 128}, {"victory", "victory", 128, 128},
    {"wave", "hi", 256, 128},
}

function SocialList.Create(root, createSlot)
    local buttons, rows, visuals = {}, {}, {}
    for i, entry in ipairs(entries) do
        local visual = createSlot(root, entry[1])
        visuals[i], buttons[i] = visual, visual.Button
        rows[i] = {slug = "social:"..entry[2], socialSlot = entry[2],
            iconKey = "emote."..entry[1], socialX = entry[3], socialY = entry[4]}
    end
    return {Root = root, Buttons = buttons, Rows = rows, Visuals = visuals}
end

return table.freeze(SocialList)
