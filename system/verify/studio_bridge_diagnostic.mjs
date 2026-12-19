// Exercise the exact Game1Bridge transport/toolbar code with local doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const source=readFileSync(new URL('../studio-plugin/Game1Bridge.server.luau',import.meta.url),'utf8');
const transportConstants=source.split(/\r?\n/).filter(line=>/^(local (LOCAL_ORIGIN|AGENT_BASE_URL|AGENT_URL|BRIDGE_URL) )/.test(line));
assert.equal(transportConstants.length,4,'test must use the four actual URL definitions');
assert.equal((source.match(/http:\/\/localhost/g)||[]).length,1);
assert.ok(!source.includes('http://127.0.0.1'),'no second alias/automatic retry');
const pre=`
local function signal()
 local f
 return {Connect=function(_,next)f=next end,Fire=function(_,...)if f then f(...)end end}
end
local click,unload=signal(),signal()
local toolbar={CreateButton=function(_,label,tooltip,icon)
 assert(label=="Check Bridge")
 return {Click=click}
end}
local plugin={Unloading=unload}
local edit,time,route,requests,claimed=true,0,"idle",0,0
local RunService={IsEdit=function() return edit end}
local work, output={},{}
local task={spawn=function(fn,...)table.insert(work,{fn,...})end}
local function flush()
 while #work>0 do local job=table.remove(work,1);job[1](table.unpack(job,2))end
end
local function warn(s)table.insert(output,s)end
local print=warn
local os={clock=function()return time end}
${transportConstants.join("\n")}
local AGENT_TOKEN,BRIDGE_TOKEN="redacted","redacted-2"
assert(AGENT_URL=="http://localhost:43821/api/agent/info" and BRIDGE_URL=="http://localhost:43137")
local HttpService={}
function HttpService:RequestAsync(query)
 requests+=1
 if query.Url==AGENT_URL then
  assert(query.Method=="GET" and query.Headers["X-Control-Token"]==AGENT_TOKEN)
  return {Success=true,Body="agent",StatusCode=200}
 end
 assert(query.Url==BRIDGE_URL.."/command" and query.Method=="GET")
 assert(query.Headers["X-Game1-Token"]==BRIDGE_TOKEN)
 if route=="idle" then error("HttpError: ConnectFail") end
 if route=="permission" then error("Permission denied query=TEMPLATE_SECRET") end
 if route=="403" then return {Success=false,StatusCode=403,Body="TEMPLATE_SECRET"} end
 return {Success=true,StatusCode=200,Body="command"}
end
function HttpService:JSONDecode(body)
 return if body=="agent" then {project="game1"} else {command="timeline-editor"}
end
local function handleTimelineEditor()
 claimed+=1
end
-- The Luau-WASM host reports injected exception strings across JSPI, outside
-- Luau's protected call. Supply the actual pcall result shapes at these two
-- engine boundaries; the test runs the real status and loop logic unchanged.
local builtinPcall=pcall
local actualPoll
local function pcall(fn,...)
 local services,request = ...
 if fn==HttpService.RequestAsync and request.Url==BRIDGE_URL.."/command" then
  if route=="idle" then requests+=1; return false,"HttpError: ConnectFail" end
  if route=="permission" then requests+=1; return false,"Permission denied query=TEMPLATE_SECRET" end
  if route=="reserved" then requests+=1; return false,"Request to private/reserved IP addresses is not allowed: TEMPLATE_SECRET" end
 end
 if fn==actualPoll and route=="bug" then return false,"TEMPLATE_SECRET" end
 return builtinPcall(fn,...)
end
`;
const checks=`
actualPoll=pollBridge
assert(#work==1);table.clear(work) -- do not run the repeating task in this mock
edit=false
runBridgePoll(false);click:Fire();flush();assert(requests==0 and output[#output]:find("Edit mode",1,true))
edit=true
local quiet=#output;runBridgePoll(false);assert(requests==1 and #output==quiet)
route="permission"
runBridgePoll(false);runBridgePoll(false)
assert(requests==3 and #output==quiet+1 and output[#output]:find("did not authorize",1,true))
time=31;runBridgePoll(false);assert(#output==quiet+2)
route="reserved"
local beforeReserved=requests;runBridgePoll(false)
assert(requests==beforeReserved+1 and output[#output]:find("reserved-IP policy",1,true))
route="403";runBridgePoll(false);assert(output[#output]:find("did not accept the credentials",1,true))
route="idle";click:Fire();flush();assert(output[#output-1]:find("answered successfully",1,true) and output[#output]:find("Open in Studio",1,true))
route="bug";runBridgePoll(false);assert(output[#output]:find("polling will continue",1,true))
route="good";runBridgePoll(false);assert(claimed==1)
unload:Fire();runBridgePoll(false);click:Fire();flush();assert(claimed==1)
for _,message in output do assert(not message:find("TEMPLATE_SECRET",1,true)) end
return true
`;
const diagnostic=source.slice(source.indexOf('local function transportProblem'),source.indexOf('local handleModelLoad'));
const poll=source.slice(source.indexOf('local function pollBridge()'));
assert(diagnostic && poll);
const vm=await LuauState.createAsync();
try {
 vm.loadstring(source,'full-game1-plugin-syntax',true);
 assert.deepEqual(await vm.loadstring([pre,diagnostic,poll,checks].join('\n'),'game1-bridge-diagnostic',true)(),[true]);
 console.log('PASS: canonical localhost on both ports, authenticated requests, true Edit gate, distinct reservation and denial without leaking or retrying, command recovery and unloading.');
} finally {vm.destroy();}
