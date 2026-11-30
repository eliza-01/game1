-- Bound both event count and UTF-8 bytes. Counts survive truncation.
-- No chat history, no other client console access, no per-frame messages.
local Buffer = {}
local MAX_ROWS, MAX_BYTES, MAX_MESSAGE = 256, 72000, 2400
local function clip(message, limit)
    if #message <= limit then return message end
    local boundary = utf8.offset(message, 0, limit + 1)
    return string.sub(message, 1, (boundary or limit+1)-1) .. " [truncated]"
end
function Buffer.New()
    return {rows={}, bytes=0, dropped=0, shortened=0, counts={warning=0,error=0,native=0,handoff=0,sampler=0,plan_skip=0,prepare_failed=0,observer_native=0,observer_sampler=0,actor_native=0,actor_sampler=0}}
end
function Buffer.Add(self, message, kind, timestamp)
    if type(message) ~= "string" then return end
    local project = message:match("^%[game1%]") or message:match("^%[M%d+%]") or message:match("^%[MONNAV")
    if not project and kind ~= "MessageError" and kind ~= "MessageWarning" then return end
    if kind == "MessageError" then self.counts.error = self.counts.error + 1 end
    if kind == "MessageWarning" then self.counts.warning = self.counts.warning + 1 end
    if message:find("[animation-coverage]",1,true) or message:find("[qa-animation]",1,true) then
        local path = message:match(" path=([%w_]+)")
        if path and self.counts[path] ~= nil then self.counts[path] = self.counts[path]+1 end
    end
    local shortened = utf8.len(message) and clip(message, MAX_MESSAGE) or "[invalid UTF-8 message omitted]"
    if message ~= shortened then self.shortened = self.shortened+1 end
    if #self.rows >= MAX_ROWS or self.bytes + #shortened > MAX_BYTES then
        self.dropped = self.dropped+1
        return
    end
    self.bytes = self.bytes+#shortened
    self.rows[#self.rows+1] = {at=timestamp, kind=kind, message=shortened}
end
return table.freeze(Buffer)
