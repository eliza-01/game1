-- Resolve only spatial candidates and previous live/desired records. A record
-- omitted in an earlier sample was necessarily UNLOADED under the old policy.
local Candidates = {}
Candidates.__index = Candidates

function Candidates.new(index, padding)
    return setmetatable({index=index, padding=padding or 16, retained={}, sampled=false}, Candidates)
end

function Candidates:Collect(position, force)
    local anchor = self.position
    local reused = not force and anchor and self.indexedRecords
        and math.abs(position.X-anchor.X) <= self.padding
        and math.abs(position.Y-anchor.Y) <= self.padding
        and math.abs(position.Z-anchor.Z) <= self.padding
    if reused and not self.mergedDirty and self.localRecords then return self.localRecords,true end
    if not reused then
        self.position = position
        self.indexedRecords = self.index:Query(position, self.padding)
        self.indexed = {}
        for _, record in ipairs(self.indexedRecords) do self.indexed[record] = true end
    end
    local records = {}
    for _, record in ipairs(self.indexedRecords) do
        if record.houseActive~=false or self.retained[record] then records[#records+1] = record end
    end
    for record in pairs(self.retained) do
        if not self.indexed[record] then records[#records+1] = record end
    end
    if self.sampled then
        for _, record in ipairs(records) do
            if record.desired == nil then record.desired = "UNLOADED" end
        end
    end
    self.sampled = true
    self.mergedDirty=false
    self.localRecords = records
    return records, reused == true
end

function Candidates:Update(record)
    local retain=(record.desired ~= nil and record.desired ~= "UNLOADED") or record.actual ~= "UNLOADED" or record.part ~= nil
    if retain == (self.retained[record]==true) then return end
    self.retained[record]=retain and true or nil
    if not self.indexed or not self.indexed[record] then self.mergedDirty=true end
end

function Candidates:Retain(records)
    for _, record in ipairs(records) do self:Update(record) end
end

-- Unloads remain independent. Nearest band and missing geometry precede
-- quality upgrades; aging is confined to a band and load class.
function Candidates.SortTransitions(transitions)
    if #transitions < 2 then return end
    table.sort(transitions, function(a, b)
        local ar, br = a.record, b.record
        local aUnload = ar.desired == "UNLOADED" and ar.actual ~= "UNLOADED"
        local bUnload = br.desired == "UNLOADED" and br.actual ~= "UNLOADED"
        if aUnload ~= bUnload then return aUnload end
        local ab, bb = ar.loadBand or 0, br.loadBand or 0
        if ab ~= bb then return ab < bb end
        local ac, bc = ar.actual == "UNLOADED", br.actual == "UNLOADED"
        if ac ~= bc then return ac end
        if a.aged ~= b.aged then return a.aged == true end
        if a.aged and a.queuedAt ~= b.queuedAt then return a.queuedAt < b.queuedAt end
        local ad, bd = ar.loadDistance or ar.distance, br.loadDistance or br.distance
        if ad == bd then return ar.order < br.order end
        return ad < bd
    end)
end

return Candidates
