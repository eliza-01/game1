-- Readiness membership is separate from spatial observation. No scheduler or Instances.
local State = {}
State.__index = State
function State.new()
    return setmetatable({dirty={}, retry={}, cold={}, priorityDirty=false}, State)
end
function State:Mark(record)
    if record.desired and (record.desired ~= "UNLOADED" or record.actual ~= "UNLOADED" or record.part) then
        self.dirty[record]=true
    end
end
function State:Update(record, queue)
    local cold=record.desired ~= nil and record.desired ~= "UNLOADED" and record.actual == "UNLOADED"
    if cold ~= (self.cold[record] == true) then self.priorityDirty=true end
    self.cold[record]=cold and true or nil
    self.retry[record]=(record.prototypeDirty and record.desired and record.desired ~= "UNLOADED") and true or nil
    if not queue.entries[record] and record.actual == "UNLOADED" and record.desired == "UNLOADED" then
        self.dirty[record]=nil
    end
end
function State:Take(includeRetry)
    local batch=self.dirty
    self.dirty={}
    if includeRetry then for record in pairs(self.retry) do batch[record]=true end end
    return batch
end
function State:ColdRecords()
    local records={}
    for record in pairs(self.cold) do records[#records+1]=record end
    return records
end
return State
