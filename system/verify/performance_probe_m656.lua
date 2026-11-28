local enabled, studio = false, false
local shared = {WaitForChild=function(_,k)return k end}
local rep = {WaitForChild=function()return shared end}
local rs = {IsStudio=function()return studio end}
game = {GetService=function(_,key)return assert(({RunService=rs,ReplicatedStorage=rep})[key]) end}
require=function(k)assert(k=='GameOptions');return {ShowPublishedDebugControls=function()return enabled end}end
table.freeze=function(t)return t end
table.clone=function(t)local out={} for k,v in pairs(t) do out[k]=v end return out end
local now,stack,labels=0,{},{}
os.clock=function()return now end
debug.profilebegin=function(label)stack[#stack+1]=label;labels[#labels+1]=label end
debug.profileend=function()assert(#stack>0);stack[#stack]=nil end
local function loadProbe()return dofile(arg[1])end
local cb=function(x)return x,nil,7 end
local off=loadProbe();assert(off.Wrap('off',cb)==cb);assert(not off.Start());off.Frame(100);assert(off.Finish()==nil and #labels==0)
enabled=true
local p=loadProbe();local wrapped=p.Wrap('test',cb)
local a,b,c=wrapped('x');assert(a=='x' and b==nil and c==7 and #stack==0 and labels[1]=='Game1/test');assert(p.Finish()==nil)
assert(p.Start());assert(not p.Start())
p.Frame(5) -- exclude interval spanning start inventory
p.Frame(.010);p.Frame(.125);p.Frame(.201)
local inner=p.Wrap('inner',function()now=now+.005;return 'ok' end)
local outer=p.Wrap('outer',function()assert(inner()=='ok');now=now+.020;return nil,42 end)
local x,y=outer();assert(x==nil and y==42)
local bad=p.Wrap('bad',function()now=now+.002;error('boom',0)end)
local ok,err=pcall(bad);assert(not ok and err=='boom' and #stack==0)
for i=1,100 do p.Wrap('bounded'..i,function()end)() end
local r=p.Finish();assert(r.heartbeat.count==3 and r.heartbeat.bins[1]==1 and r.heartbeat.bins[6]==1 and r.heartbeat.bins[8]==1)
assert(r.heartbeat.maxMs==201 and math.abs(r.scopes.outer.maxMs-25)<1e-8 and r.scopes.outer.over16Ms==1)
assert(math.abs(r.scopes.inner.totalMs-5)<1e-8 and r.scopes.inner.over4Ms==1 and r.scopes.bad.calls==1)
local n=0;for _ in pairs(r.scopes) do n=n+1 end;assert(n==64)
assert(p.Finish()==nil and p.Start());wrapped('new');local fresh=p.Finish();assert(fresh.scopes.test.calls==1 and fresh.scopes.outer==nil)
enabled=false;studio=true;local s=loadProbe();assert(s.Start() and s.Finish())
print('M656 probe: OFF identity, marker balance, nil returns, nested timing, error propagation, frame histogram, cap, restart PASS')
