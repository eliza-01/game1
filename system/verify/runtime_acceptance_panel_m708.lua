-- Run the real panel with deterministic engine doubles, not Roblox rendering.
table.freeze=function(t) return t end
local protocol=dofile('src/shared/dev/RuntimeAcceptanceProtocol.luau')
local function signal()
 local s={handlers={}}
 function s:Connect(fn) self.handlers[#self.handlers+1]=fn end
 function s:Fire(...) for _,fn in ipairs(self.handlers) do fn(...) end end
 return s
end
local objects={}
Instance={new=function(class)
 local obj={ClassName=class,Activated=signal(),signals={}}
 function obj:GetPropertyChangedSignal(key) self.signals[key]=self.signals[key] or signal(); return self.signals[key] end
 objects[#objects+1]=obj; return obj
end}
local function value(...) return {...} end
UDim2={new=value,fromOffset=value}; UDim={new=value}; Vector2={new=value}; Color3={fromRGB=value}
Enum=setmetatable({},{__index=function(t,k) local v=setmetatable({},{__index=function(_,x) return x end});t[k]=v;return v end})
local now=1000; local tasks={}; local calls={}; local index=1; local startedAt; local failSave=false
local remote={IsA=function(_,c) return c=='RemoteFunction' end}
function remote:InvokeServer(action,id,verdict,payload)
 calls[#calls+1]={action,id,verdict,payload}
 if action=='status' then return {ok=true,index=index} end
 if action=='begin' then return {ok=true,code='123:abc',index=index} end
 if action=='finish' then
  if failSave then failSave=false;return {ok=false,error='retry'} end
  index=index+1;return {ok=true,index=index,stored=true,code='123:abc'}
 end
 return {ok=true}
end
local services={ReplicatedStorage={WaitForChild=function(_,name) if name=='Game1RuntimeAcceptance' then return remote end;return {WaitForChild=function(_,n) return {WaitForChild=function(_,x) return x end} end} end},Workspace={GetServerTimeNow=function() return now end},HttpService={JSONEncode=function() return '{}' end}}
game={GetService=function(_,n) return services[n] end}
script={Parent={WaitForChild=function(_,n) return n end}}
local capture={Start=function() startedAt=now;return true,now end,Finish=function() return {startedAt=startedAt,endedAt=now} end}
require=function(n) if n=='RuntimeAcceptanceProtocol' then return protocol end;assert(n=='RuntimeAcceptanceCapture');return capture end
task={delay=function(_,fn) tasks[#tasks+1]=fn end}
local file=assert(io.open('src/client/dev/RuntimeAcceptancePanel.luau'));local source=file:read('*a');file:close()
source=source:gsub('generation%+=1','generation=generation+1')
local panel=assert(load(source))()
local parent=Instance.new('Frame'); parent.Visible=true;parent.Parent={}
local qa=panel.Mount(parent,{SetAttribute=function() error('QA must not close LD') end})
local function button(text) for _,o in ipairs(objects) do if o.Text==text then return o end end;error(text) end
local function tick(t) now=t;local current=tasks;tasks={};for _,fn in ipairs(current) do fn() end end
qa.show(); assert(#calls==1 and calls[1][1]=='status' and not qa.isActive())
local start=button('Начать тест');local pass=button('Всё работает — сохранить');local fail=button('Есть проблема — сохранить');local skip=button('Пропустить тест');local retry=button('Повторить сохранение')
start.Activated:Fire();assert(qa.view.Visible and parent.Visible and qa.isActive() and not pass.Visible and fail.Visible and skip.Visible)
pass.Activated:Fire();assert(#calls==2) -- early pass rejected even if event fired
parent.Visible=false;parent.signals.Visible:Fire();local mini
for _,o in ipairs(objects) do if o.Parent==parent.Parent then mini=o end end
assert(mini.Visible and mini.Text:find('00:30',1,true))
tick(1029.5);assert(not pass.Visible and mini.Text:find('00:01',1,true))
tick(1030);assert(pass.Visible);parent.Visible=true;parent.signals.Visible:Fire();assert(not mini.Visible)
pass.Activated:Fire();assert(calls[#calls][3]=='PASS' and not qa.isActive() and start.Visible and not pass.Visible)
tick(1031);assert(#tasks==0 and #calls==3) -- stale timer cannot start next case
start.Activated:Fire();failSave=true;fail.Activated:Fire();assert(retry.Visible and calls[#calls][3]=='FAIL')
retry.Activated:Fire();assert(start.Visible and not retry.Visible)
start.Activated:Fire();skip.Activated:Fire();assert(calls[#calls][3]=='SKIP' and not qa.isActive())
start.Activated:Fire();tick(now+120);assert(calls[#calls][3]=='INCOMPLETE' and not qa.isActive() and start.Visible)
for _,c in ipairs(protocol.Cases) do
 assert(c.target>=c.minimum and c.target<protocol.MaxCaptureSeconds and #c.expected>0)
 local remain,ready,expired=protocol.ClockState(c,0);assert(remain==c.target and not ready and not expired)
 remain,ready,expired=protocol.ClockState(c,c.target);assert(remain==0 and ready and not expired)
 remain,ready,expired=protocol.ClockState(c,120);assert(remain==0 and ready and expired)
end
print('M708 manual start, countdown, collapse, early verdict, retry, timeout and no auto-next PASS')
