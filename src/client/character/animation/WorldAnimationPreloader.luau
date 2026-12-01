-- Demand-only content warm. The existing MNPC distance observer owns demand.
-- No global startup fetch, Animator, track or additional frame subscription.
local ContentProvider = game:GetService("ContentProvider")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Monster = require(Shared:WaitForChild("monster"):WaitForChild("MonsterAnimationRegistry"))
local Npc = require(Shared:WaitForChild("npc"):WaitForChild("NpcAnimationRegistry"))
local NativeLower = require(Shared:WaitForChild("animation"):WaitForChild("NativeActorLowerRegistry"))
local Preloader = {}
local BATCH = 4
local RETRY_SECONDS = 15
local plans, loaded, failedUntil = {}, {}, {}
local wanted = {}
local signature = ""
local running = false
local wakeAt = math.huge
local priority = {idle = 1, walk = 2, run = 3, combat_idle = 4, attack = 5, death = 6, death_idle = 7}

local function planFor(key)
    if plans[key] then return plans[key] end
    local kind, slug = key:match("^(%a+):(.+)$")
    local registry = kind == "monster" and Monster or kind == "npc" and Npc
    local profile = registry and registry.profiles and registry.profiles[slug]
    local ids = {}
    local function add(id, rank)
        if id:match("^rbxassetid://%d+$") and (not ids[id] or rank < ids[id]) then ids[id] = rank end
    end
    if profile then
        for slot, rows in pairs(profile.slots or {}) do
            for _, row in ipairs(rows) do add(tostring(row.animationId or ""), priority[slot] or 20) end
        end
    end
    -- Derived native Lower clips are eligible only for this exact actor profile.
    if kind and slug then
        local prefix = kind .. "|" .. slug .. "|"
        for nativeKey, row in pairs(NativeLower) do
            if nativeKey:sub(1, #prefix) == prefix then add("rbxassetid://" .. tostring(row.assetId or ""), 5) end
        end
    end
    local result = {}
    for id in pairs(ids) do table.insert(result, id) end
    table.sort(result, function(a, b)
        if ids[a] ~= ids[b] then return ids[a] < ids[b] end
        return a < b
    end)
    plans[key] = result
    return result
end

local function nextBatch(now)
    local batch, seen = {}, {}
    local retry = math.huge
    for _, key in ipairs(wanted) do
        for _, id in ipairs(planFor(key)) do
            if not loaded[id] and not seen[id] then
                seen[id] = true
                local untilTime = failedUntil[id] or 0
                if untilTime > now then
                    retry = math.min(retry, untilTime)
                else
                    table.insert(batch, id)
                    if #batch >= BATCH then return batch, retry end
                end
            end
        end
    end
    return batch, retry
end

local function work()
    while true do
        local batch, retry = nextBatch(os.clock())
        if #batch == 0 then
            wakeAt = retry
            running = false
            return
        end
        local requests, successes = {}, {}
        for _, id in ipairs(batch) do
            local animation = Instance.new("Animation")
            animation.AnimationId = id
            table.insert(requests, animation)
        end
        local ok, err = pcall(function()
            ContentProvider:PreloadAsync(requests, function(asset, status)
                if status == Enum.AssetFetchStatus.Success then
                    local numeric = tostring(asset):match("%d+$")
                    if numeric then successes["rbxassetid://" .. numeric] = true end
                end
            end)
        end)
        if not ok then warn("[game1][world-animation] demand preload: " .. tostring(err)) end
        for _, animation in ipairs(requests) do
            local id = animation.AnimationId
            if ok and successes[id] then
                loaded[id] = true
                failedUntil[id] = nil
            else
                failedUntil[id] = os.clock() + RETRY_SECONDS
            end
            animation:Destroy()
        end
        -- Re-read demand after each yielding batch. An in-flight engine fetch
        -- cannot be cancelled; departed profiles never get another batch.
        task.wait()
    end
end

function Preloader.Update(distances)
    local ordered = {}
    for key in pairs(distances) do table.insert(ordered, key) end
    table.sort(ordered, function(a, b)
        if distances[a] ~= distances[b] then return distances[a] < distances[b] end
        return a < b
    end)
    local nextSignature = table.concat(ordered, "\n")
    if signature ~= nextSignature then
        signature, wanted, wakeAt = nextSignature, ordered, 0
    end
    if not running and #wanted > 0 and os.clock() >= wakeAt then
        running = true
        task.spawn(work)
    end
end
return table.freeze(Preloader)
