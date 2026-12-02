-- Pure TTL/LRU policy. Live demand is never evicted, even above the idle cap.
local Retention = {}
function Retention.Expired(records, wanted, now, ttl, maxIdle)
    local expired, idle = {}, {}
    for key, record in pairs(records) do
        if not wanted[key] then
            local last = record.lastUsed or 0
            if now-last >= ttl then expired[#expired+1] = key
            else idle[#idle+1] = {key=key,last=last} end
        end
    end
    if #idle > maxIdle then
        table.sort(idle,function(a,b)
            if a.last == b.last then return a.key < b.key end
            return a.last < b.last
        end)
        for i=1,#idle-maxIdle do expired[#expired+1] = idle[i].key end
    end
    return expired
end
return table.freeze(Retention)
