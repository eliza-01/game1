import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const source=readFileSync(new URL('../../src/client/inventory/SkillClient.luau',import.meta.url),'utf8');
const code=`
local function signal()
 local callbacks={}
 return {Connect=function(_,fn) table.insert(callbacks,fn);return {Disconnect=function() end} end,
 Fire=function(_,...) for _,fn in ipairs(callbacks) do fn(...) end end}
end
local tasks={}
local spawned={}
local task={spawn=function(fn) local co=coroutine.create(fn);table.insert(spawned,co);assert(coroutine.resume(co)) end,delay=function(_,fn) table.insert(tasks,fn) end}
local now=100
local game={GetService=function(_,name) assert(name=='Workspace');return {GetServerTimeNow=function()return now end} end}
local create=function() ${source} end
local remoteEvent=signal()
local request={Name='SkillRequest',IsA=function(_,c)return c=='RemoteEvent' end,FireServer=function(self,...)self.args=table.pack(...) end}
local event={Name='SkillState',IsA=function(_,c)return c=='RemoteEvent' end,OnClientEvent=remoteEvent}
local hang=false
local snapshot={Name='SkillSnapshot',IsA=function(_,c)return c=='RemoteFunction' end,InvokeServer=function() if hang then coroutine.yield() end;return {ready=true,skills={'town_teleport','house_teleport'},cooldowns={town_teleport=110}} end}
local children={}
local folder={ChildAdded=signal(),ChildRemoved=signal(),FindFirstChild=function(_,name)return children[name] end}
local state,updates
updates=0
local client=create().Create(folder,function(value)state=value;updates+=1 end)
assert(not state.ready and not client.Cast('town_teleport'))
for _,obj in {request,event,snapshot} do children[obj.Name]=obj;folder.ChildAdded:Fire(obj) end
assert(state.ready and state.skills[1]=='town_teleport' and state.skills[2]=='house_teleport')
assert(client.Remaining('town_teleport')==10 and client.Remaining('house_teleport')==0)
assert(client.Cast('house_teleport') and request.args.n==1 and request.args[1]=='house_teleport')
remoteEvent:Fire({status='started',skillId='house_teleport',serial=7,destination='plot',endsAt=103})
assert(state.active.serial==7 and state.active.skillId=='house_teleport')
remoteEvent:Fire({status='resolved',skillId='house_teleport',serial=7,cooldownEndsAt=130})
assert(state.active==nil and client.Remaining('town_teleport')==10 and client.Remaining('house_teleport')==30)
now=110
assert(client.Cast('town_teleport') and request.args.n==1 and request.args[1]=='town_teleport' and client.Remaining('house_teleport')==20)
hang=true;client.Refresh();local old=spawned[#spawned];assert(coroutine.status(old)=='suspended')
children.SkillSnapshot=nil;folder.ChildRemoved:Fire(snapshot);assert(not state.ready)
local replacement={Name='SkillSnapshot',IsA=function(_,c)return c=='RemoteFunction' end,InvokeServer=function()return {ready=true,skills={'new_skill'},cooldowns={}} end}
children.SkillSnapshot=replacement;folder.ChildAdded:Fire(replacement)
assert(state.ready and state.skills[1]=='new_skill')
assert(coroutine.resume(old));assert(state.ready and state.skills[1]=='new_skill')
for _,timer in ipairs(tasks) do timer() end
assert(state.ready and state.skills[1]=='new_skill')
client.Destroy()
return updates
`;
const state=await LuauState.createAsync();
try {const fn=state.loadstring(code,'skill-client',true);await fn();console.log('PASS: skill client late remotes, snapshot, cast, events, cooldown, removal');}
finally {state.destroy();}
