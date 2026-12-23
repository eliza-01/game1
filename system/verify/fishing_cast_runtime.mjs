import {readFileSync} from "node:fs";
import {LuauState} from "luau-web";
import assert from "node:assert/strict";
const root=new URL("../../",import.meta.url);const read=f=>readFileSync(new URL(f,root),"utf8");
const vm=await LuauState.createAsync();
const code=["local function module()",read("src/shared/fishing/FishingCastPolicy.luau"),"end",String.raw`
local P=module()
local function select(entry,target,wet,visible)
 local probes=0
 local result=P.Select(entry,target,entry,function(d,last) probes+=1;assert(d>last and d-last<=.50001);return if wet(d) then d else nil end,visible or function()return true end)
 assert(probes<=163);return result
end
assert(select(2,40,function()return true end)==40)
assert(select(2,40,function(d)return d<=15 end)==13.5) -- buffer before bank
assert(select(2,40,function(d)return d<=3 or d>=4 end)==2.5) -- never cross a narrow first bank/gap
assert(select(8,40,function(d)return d<=12 or d>=16 end)==10.5)
assert(select(14,8,function()return true end)==14) -- desired distance below the entry distance
assert(select(2,40,function()return true end,function(d)return d<=17 end)==17)
assert(select(2,40,function()return true end,function()return false end)==nil)
return true`].join("\n");
try{assert.deepEqual(await vm.loadstring(code,"fishing-cast",true)(),[true]);vm.loadstring(read("src/shared/fishing/FishingWater.luau"),"FishingWater",true);console.log("PASS: open water, short pond, margins, islands, blocked line, and bounded cast range");}finally{vm.destroy();}
