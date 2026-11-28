-- One synchronous pending transition per placement. No new scheduler/worker.
-- Desired and Actual remain on the placement; a fallback can differ from Desired.
local Queue = {}
Queue.__index = Queue
local AGE_SECONDS = 2 -- wall-clock age, independent of observations

function Queue.new(sortTransitions, clock)
    return setmetatable({entries={}, ordered={}, tick=0, dirty=false, sort=sortTransitions, clock=clock or os.clock}, Queue)
end

function Queue:Begin(position, force)
    self.tick = self.tick + 1
    if force or self.position ~= position then self.dirty = true end
    self.position = position
end

function Queue:Remove(record)
    if self.entries[record] then
        self.entries[record] = nil
        self.dirty = true
    end
end

function Queue:Set(record, variant, prototype, metadata, force)
    force = force == true
    if not variant or (variant == record.actual and not force) then self:Remove(record); return end
    local entry = self.entries[record]
    if entry and entry.desired == record.desired and entry.variant == variant
        and entry.prototype == prototype and entry.metadata == metadata
        and entry.actual == record.actual and entry.force == force then return end
    self.entries[record] = {record=record, desired=record.desired, actual=record.actual,
        variant=variant, prototype=prototype, metadata=metadata, force=force,
        queuedAt=self.clock(), aged=false, createdAt=self.diagnostics and self.diagnostics.enabled and self.diagnostics.clock() or nil}
    self.dirty = true
end

function Queue:Ordered(distance)
    local count, maxAge = 0, 0
    for _, entry in pairs(self.entries) do
        if self.diagnostics and self.diagnostics.enabled then
            count = count + 1
            if entry.createdAt and entry.createdAt >= self.diagnostics.startedAt then maxAge = math.max(maxAge, self.diagnostics.clock()-entry.createdAt) end
        end
        local aged = self.clock() - entry.queuedAt >= AGE_SECONDS
        if entry.aged ~= aged then entry.aged = aged; self.dirty = true end
    end
    if self.diagnostics and self.diagnostics.enabled then
        self.diagnostics:Peak("queueSize", count)
        self.diagnostics:Peak("queueAgeMs", maxAge*1000)
    end
    if self.dirty then
        local ordered = {}
        for _, entry in pairs(self.entries) do
            distance(entry.record, self.position)
            ordered[#ordered+1] = entry
        end
        self.sort(ordered)
        if self.diagnostics and self.diagnostics.enabled and #ordered > 1 then self.diagnostics:Add("localSorts") end
        self.ordered = ordered
        self.dirty = false
    end
    return self.ordered
end

function Queue:Attempted(entry)
    -- A missing composite proxy is retried, but must not monopolize an aged
    -- reservation or prevent other requests from receiving a turn.
    if self.entries[entry.record] ~= entry then return end
    if entry.aged then self.dirty = true end
    entry.queuedAt = self.clock()
    entry.aged = false
end

return Queue
