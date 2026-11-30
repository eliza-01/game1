-- One authoring batch owns one detached source per asset ID. A case owns only
-- its copy, so cleanup or RegisterAnimationClip cannot invalidate another case.
local Cache = {}
Cache.__index = Cache

function Cache.new(fetchOwned)
    return setmetatable({fetchOwned = fetchOwned, sources = {}, failures = {},
        requests = 0, hits = 0, copies = 0, closed = false}, Cache)
end

function Cache:Copy(assetId)
    assert(not self.closed, "clip cache closed")
    local key = tostring(assetId)
    local source = self.sources[key]
    if source then
        self.hits = self.hits + 1
    elseif self.failures[key] then
        self.hits = self.hits + 1
        error(self.failures[key], 2)
    else
        self.requests = self.requests + 1
        local ok, value = pcall(self.fetchOwned, key)
        if not ok or not value then
            self.failures[key] = tostring(value or "empty clip response")
            error(self.failures[key], 2)
        end
        source = value
        self.sources[key] = source
    end
    local copy = assert(source:Clone(), "cached clip cannot be cloned: " .. key)
    self.copies = self.copies + 1
    return copy
end

function Cache:Stats()
    local failures = 0
    for _ in pairs(self.failures) do failures = failures + 1 end
    return {requests = self.requests, hits = self.hits, copies = self.copies, failedIds = failures}
end

function Cache:Destroy()
    if self.closed then return end
    self.closed = true
    for _, source in pairs(self.sources) do source:Destroy() end
    self.sources = {}
    self.failures = {}
end

return Cache
