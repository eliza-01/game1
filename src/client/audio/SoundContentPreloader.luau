-- Typed, non-blocking content warm. One temporary, unparented Sound probe;
-- no playback, remotes, frame subscription or independent retry timer.
local ContentProvider=game:GetService("ContentProvider")
local Preloader={}
local MAX_QUEUED=64
local RETRY_SECONDS=10
local queue, nextAllowed, warned={},{},{}
local count, sequence=0,0
local running=false
local inFlight=nil
local function work()
    while count>0 do
        local best
        for _,item in pairs(queue) do
            if not best or item.priority>best.priority or (item.priority==best.priority and item.order<best.order) then best=item end
        end
        local id=best.id
        queue[id]=nil;count=count-1;inFlight=id
        local probe=Instance.new("Sound")
        probe.SoundId=id
        local status=nil
        local ok,err=pcall(function()
            ContentProvider:PreloadAsync({probe},function(_,result) status=result end)
        end)
        probe:Destroy()
        local success=ok and status==Enum.AssetFetchStatus.Success
        -- Even a successful fetch is not a permanent guarantee against engine
        -- eviction. A later cold playback can re-request after the cooldown.
        nextAllowed[id]=os.clock()+RETRY_SECONDS
        if not success and not warned[id] then
            warned[id]=true
            warn("[game1][sounds] preload failed: "..id.." · "..tostring(ok and (status or "no fetch callback") or err))
        end
        inFlight=nil
        if count>0 then task.wait() end
    end
    running=false
end
local function enqueue(id,priority)
    if type(id)~="string" or not id:match("^rbxassetid://%d+$") or id==inFlight or (nextAllowed[id] or 0)>os.clock() then return end
    local current=queue[id]
    if current then current.priority=math.max(current.priority,priority);return end
    if count>=MAX_QUEUED then
        local weakest
        for _,item in pairs(queue) do
            if not weakest or item.priority<weakest.priority or (item.priority==weakest.priority and item.order>weakest.order) then weakest=item end
        end
        if not weakest or weakest.priority>=priority then return end
        queue[weakest.id]=nil;count=count-1
    end
    sequence=sequence+1;queue[id]={id=id,priority=priority,order=sequence};count=count+1
end
local function wake()
    if not running and count>0 then running=true;task.defer(work) end
end
function Preloader.Request(id,priority)
    enqueue(id,priority);wake()
end
function Preloader.WarmCues(cues,priority)
    -- First variant of every group before extra variants; equal Audio IDs
    -- coalesce. Never iterate inactive sounds in the audio frame loop.
    local depth=1
    while true do
        local more=false
        for _,cue in ipairs(cues) do
            local v=cue.variants[depth]
            if v then
                more=true
                if v.volume>0 then enqueue("rbxassetid://"..v.assetId,priority) end
            end
        end
        if not more then break end
        depth=depth+1
    end
    wake()
end
return table.freeze(Preloader)
