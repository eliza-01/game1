-- Shared projection reader. Unbound/muted output never starts audio work.
local Data = require(script.Parent:WaitForChild("SoundEnvironmentData"))
local Cues = {}
Cues.RemoteName = "WorldInteractionSound"
Cues.FireSourceTag = "Game1WorldInteractionFire"
Cues.FireLoop = "fire_crackle_loop"
Cues.CookLoop = "cook_boil_loop"
Cues.TorchLoop = "torch_burn_loop"
Cues.TorchSourceTag = "Game1WorldTorchAudio"

local loopNames = table.freeze({[Cues.FireLoop]=true, [Cues.CookLoop]=true, [Cues.TorchLoop]=true})
local events = {
    "door_open", "door_close", "shutter_open", "shutter_close", "chest_open", "chest_close",
    "lock", "unlock", "fire_ignite", "fire_extinguish", "pot_place", "pot_remove",
    "cook_start", "cook_ready", "meal_collect", Cues.FireLoop, Cues.CookLoop, Cues.TorchLoop,
}
-- Fishing shares the existing spatial one-shot transport and voice pool.
local fishing = {
    "fishing_cast", "fishing_land", "fishing_wait", "fishing_tug", "fishing_pull",
    "fishing_catch", "fishing_miss", "fishing_end", "fishing_stop",
}
local rows, shots, warm = {}, {}, {}
for _, name in ipairs(fishing) do events[#events + 1] = name end
for _, name in ipairs(events) do
    local bank = if name == Cues.TorchLoop then Data.assetLoops elseif name:sub(1,8) == "fishing_" then Data.fishing else Data.interactions
    local ref = (bank or {})[name]
    local cue = type(ref) == "string" and (Data.cues or {})[ref]
    if type(cue) ~= "table" or type(cue.variants) ~= "table" then continue end
    local radius = 0
    for _, variant in ipairs(cue.variants) do
        if type(variant.volume) == "number" and variant.volume > 0
            and type(variant.distance) == "number" and variant.distance <= 300 then
            radius = math.max(radius, variant.distance)
        end
    end
    if radius > 0 then
        local row = table.freeze({cue = cue, radius = radius})
        rows[name] = row
        if not loopNames[name] then
            shots[name] = row
            warm[#warm + 1] = cue
        end
    end
end

function Cues.Shot(name) return type(name) == "string" and shots[name] or nil end
function Cues.HasShots() return #warm > 0 end
function Cues.WarmShots() return warm end
function Cues.Loop(name)
    if loopNames[name] then return rows[name] end
    return nil
end
function Cues.HasLoops() return rows[Cues.FireLoop] ~= nil or rows[Cues.CookLoop] ~= nil or rows[Cues.TorchLoop] ~= nil end
return table.freeze(Cues)
