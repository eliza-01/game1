-- Lifecycle regression: mimic a provider returning the same Instance per ID.
local Cache = dofile('system/tools/native_animation_layers/ClipSessionCache.lua')
local methods = {}
local function clip(id)
    return setmetatable({id = id, poses = 42, destroyed = false}, {__index = methods})
end
function methods:Clone()
    assert(not self.destroyed, 'cloning destroyed sequence')
    local c = clip(self.id); c.poses = self.poses; return c
end
function methods:Destroy() self.destroyed = true; self.poses = 0 end
local provider = {A = clip('A'), B = clip('B')}
local fetches, owned = {}, {}
local function fetch(id)
    fetches[id] = (fetches[id] or 0) + 1
    if not provider[id] then error('missing ' .. id) end
    -- Preview.LoadSequence transfers only an owned copy.
    owned[id] = provider[id]:Clone()
    return owned[id]
end
for batch = 1, 2 do
    local cache = Cache.new(fetch)
    local a = cache:Copy('A'); a.poses = 0; a:Destroy()
    local b = cache:Copy('B'); b:Destroy()
    local again = cache:Copy('A'); assert(again.poses == 42 and again ~= owned.A)
    again:Destroy()
    for i = 1, 2 do
        local ok, err = pcall(function() cache:Copy('bad') end)
        assert(not ok and tostring(err):find('missing bad', 1, true))
    end
    local stats = cache:Stats()
    assert(stats.requests == 3 and stats.hits == 2 and stats.copies == 3 and stats.failedIds == 1)
    cache:Destroy(); cache:Destroy()
    assert(owned.A.destroyed and owned.B.destroyed)
    assert(not provider.A.destroyed and not provider.B.destroyed)
    assert(fetches.A == batch and fetches.B == batch and fetches.bad == batch)
    assert(not pcall(function() cache:Copy('A') end))
end
print('M685a clip cache ownership / failed-ID / repeat batch contracts passed')
