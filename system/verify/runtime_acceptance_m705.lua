-- Exercise the actual service and buffer with narrow engine doubles (not Roblox).
local clock=0
os.clock=function() return clock end
table.freeze=function(t) return t end
local Buffer=dofile('src/shared/dev/AcceptanceLogBuffer.luau')
local Protocol=dofile('src/shared/dev/RuntimeAcceptanceProtocol.luau')
local b=Buffer.New()
Buffer.Add(b,'ordinary output','MessageOutput',0)
assert(#b.rows==0)
Buffer.Add(b,'[M703][animation-coverage] token=3 path=native reason=-','MessageOutput',1)
Buffer.Add(b,'[M705][qa-animation] path=actor_sampler key=npc','MessageOutput',2)
Buffer.Add(b,'[game1] '..string.rep('я',1800),'MessageWarning',3)
assert(utf8.len(b.rows[3].message) and b.shortened==1)
for i=1,300 do Buffer.Add(b,'[M703][animation-coverage] path=handoff','MessageWarning',i) end
assert(b.counts.native==1 and b.counts.actor_sampler==1 and b.counts.handoff==300)
assert(b.counts.warning==301 and b.dropped>0 and #b.rows<=256 and b.bytes<=72000)
local function signal()
    local s={handlers={}}
    function s:Connect(fn)
        local token={active=true,fn=fn}
        self.handlers[#self.handlers+1]=token
        function token:Disconnect() self.active=false end
        return token
    end
    function s:Fire(...) for _,c in ipairs(self.handlers) do if c.active then c.fn(...) end end end
    function s:Count() local n=0; for _,c in ipairs(self.handlers) do if c.active then n=n+1 end end; return n end
    return s
end
local owner={UserId=42,GetNetworkPing=function() return .1 end}
local other={UserId=43,GetNetworkPing=function() return .1 end}
local players={PlayerRemoving=signal(),GetPlayers=function() return {owner,other} end}
local run={Heartbeat=signal(),IsStudio=function() return false end}
local logs={MessageOut=signal()}
local pendingTasks={}
task={delay=function(_,fn) pendingTasks[#pendingTasks+1]=fn end}
local remote
Instance={new=function(class) assert(class=='RemoteFunction'); remote={}; return remote end}
workspace={GetServerTimeNow=function() return 1000+clock end}
local attempts,writes=0,0
local datastore={SetAsync=function(_,key,report)
    attempts=attempts+1
    assert(#key==32 and report.schema==1 and #report.cases<=8)
    if attempts==1 then error('simulated throttling') end
    writes=writes+1
end}
local ds={GetDataStore=function(_,name) assert(name==Protocol.Store); return datastore end}
local http={GenerateGUID=function() return '12345678-1234-1234-1234-123456789012' end,
    JSONEncode=function(_,row) return row.tooLarge and string.rep('x',Protocol.MaxCaseBytes+1) or '{}' end,
    JSONDecode=function(_,payload) return {schema=1,caseId=payload} end}
local dev={WaitForChild=function(_,name) return name end}
local shared={WaitForChild=function(_,name) return name=='dev' and dev or name end}
local services={Players=players,RunService=run,ReplicatedStorage={WaitForChild=function() return shared end},HttpService=http,LogService=logs,Stats={GetTotalMemoryUsageMb=function() return 100 end},DataStoreService=ds}
game={CreatorType='User',CreatorId=42,GameId=123,PlaceId=456,PlaceVersion=7,JobId='server',GetService=function(_,name) return services[name] end}
Enum={CreatorType={User='User'}}
local enabled=true
game.CreatorType="Group"
script={Parent={WaitForChild=function(_,name) return name end}}
local mods={RuntimeAcceptanceProtocol=Protocol,AcceptanceLogBuffer=Buffer,PublishedDebugAccess={ServerEnabled=function() return true end,ServerAllowed=function() return enabled end},RuntimeVersion={Version='test'}}
require=function(name) return assert(mods[name],name) end
warn=function() end
local f=assert(io.open('src/server/dev/RuntimeAcceptanceService.luau','r')); local source=f:read('*a'); f:close()
source=source:gsub('([%w_%.]+)%s*%+=%s*([%w_%.]+)','%1 = %1 + %2'):gsub('([%w_%.]+)%s*%-=%s*([%w_%.]+)','%1 = %1 - %2')
local Service=assert(load(source))()
Service.Start()
local function call(player,...) return remote.OnServerInvoke(player,...) end
enabled=false
assert(not call(other,'begin','idle').ok and logs.MessageOut:Count()==0 and run.Heartbeat:Count()==0)
enabled=true
assert(call(other,'status').ok and call(other,'begin','idle').ok)
assert(call(other,'cancel').ok)
players.PlayerRemoving:Fire(other)
assert(logs.MessageOut:Count()==0 and run.Heartbeat:Count()==0)
assert(not call(owner,'begin','bow').ok)
assert(call(owner,'begin','idle').ok and call(owner,'begin','idle').ok)
assert(logs.MessageOut:Count()==1 and run.Heartbeat:Count()==1)
run.Heartbeat:Fire(.02); logs.MessageOut:Fire('[game1] server test',{Name='MessageOutput'})
clock=30
assert(not call(owner,'finish','idle','PASS','idle').ok)
assert(attempts==1 and writes==0 and logs.MessageOut:Count()==0 and run.Heartbeat:Count()==0)
assert(call(owner,'status').pending and call(owner,'status').index==1)
assert(not call(owner,'begin','route').ok)
clock=34
local result=call(owner,'finish','idle','PASS','idle')
assert(result.ok and result.index==2 and result.stored and writes==1)
assert(call(owner,'finish','idle','PASS','idle').ok and writes==1 and attempts==2)
assert(call(owner,'begin','route').ok)
clock=190; pendingTasks[#pendingTasks]()
assert(logs.MessageOut:Count()==0 and run.Heartbeat:Count()==0)
assert(call(owner,'finish','route','PASS','route').repeatCase)
assert(call(owner,'begin','route').ok)
players.PlayerRemoving:Fire(owner)
assert(logs.MessageOut:Count()==0 and run.Heartbeat:Count()==0)
print('M705 buffer, authorization, idempotent retry, order, timeout and cleanup PASS')
