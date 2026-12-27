import {readFileSync} from "node:fs";
import {LuauState} from "luau-web";
const state=await LuauState.createAsync();
for(const path of ["src/server/npc/BufferEffects.luau","src/client/npc/NpcBufferController.luau","src/client/npc/BufferCoins.luau","src/client/dev/GameplayBufferController.luau","src/server/dev/GameplayTestService.luau"]){
  state.loadstring(readFileSync(path,"utf8"),path,true);
}
const source=readFileSync("src/server/npc/NpcBufferService.luau","utf8");
const body=source.slice(source.indexOf("local Service = {}")).replace("return table.freeze(Service)","");
const effectSource=readFileSync("src/server/npc/BufferEffects.luau","utf8");
const effectBody=effectSource.slice(effectSource.indexOf("local Buffer={}"));
const stackSource=readFileSync("src/server/inventory/ItemStackInventory.luau","utf8");
const pre=String.raw`
local Players={PlayerRemoving={Connect=function() end}}
local nodes={}
local remotes={}
local RS={WaitForChild=function() return remotes end}
local Instance={new=function(class)
 local o={ClassName=class}
 nodes[class]=o
 if class=="RemoteEvent" then function o:FireClient(...) self.sent={...} end end
 return o
end}
local enabled=true
local Interaction={IsAllowed=function()return enabled end}
local Catalog={roles={r={bufferId="b"}},buffers={b={title="test",offers={{effect="might",price=5},{effect="wind",price=0}}}}}
local Buffs={}
function Buffs.Resolve(effect,level)
 if effect~="might" and effect~="wind" then return nil end
 local grade=if level<10 then "d" else "c"
 return {id="skill_"..effect.."_"..grade,minLevel=if grade=="d" then 1 else 10,maxLevel=if grade=="d" then 9 else 19}
end
function Buffs.Eligible(definition,level)return definition.minLevel<=level and level<=definition.maxLevel end
local Stack=(function()
`+stackSource+String.raw`
end)()
local Kind={IsStack=function()return true end,IsUnique=function()return false end}
local stack=Stack.Create({Get=function(id)if id==61 then return {maxStack=1000} end end},30,nil,Kind)
local Economy={SessionGoldItemId=61}
local Inventory={IsTransactionalAvailable=function()return true end,Count=function(owner,id)return stack.Count(owner,id) end,
 Take=function(owner,items)return stack.Apply({[owner]={take=items,give={}}}) end,
 Grant=function(owner,items)return stack.Apply({[owner]={take={},give=items}}) end}
local applyResult=true
local grants=0
local Effects={CanCast=function()return true end,Apply=function()if applyResult then grants+=1 end;return applyResult end}
local BufferEffects=(function()
`+effectBody+String.raw`
end)()
local level=9
local character={Parent=true,GetAttribute=function(_,n)if n=="LifeState" then return "Alive" elseif n=="Level" then return level end end}
local npc={IsA=function(_,c)return c=="Model" end,GetAttribute=function()return "r" end}
local player={Parent=Players,Character=character,UserId=7,GetAttribute=function()return nil end}
assert(Inventory.Grant(player,{[61]=10}))
local function balance() return Inventory.Count(player,61) end
local warn=function()end
`;
const tests=String.raw`
Service.Start()
assert(Service.Open(player,npc,"b"))
local buy=nodes.RemoteFunction.OnServerInvoke
Economy.SessionGoldItemId=nil
local a=buy(player,"wind","skill_wind_d")
assert(a.ok and balance()==10 and grants==1,"free")
Economy.SessionGoldItemId=61
a=buy(player,"might","skill_might_d")
assert(a.ok and balance()==5 and grants==2,"purchase")
a=buy(player,"might","skill_might_d")
assert(a.ok and balance()==0 and grants==3,"refresh")
a=buy(player,"might","skill_might_d")
assert(not a.ok and balance()==0 and grants==3,"insufficient")
assert(Inventory.Grant(player,{[61]=5}));applyResult=false
a=buy(player,"might","skill_might_d")
assert(not a.ok and balance()==5,"refund")
applyResult=true;enabled=false
a=buy(player,"might","skill_might_d")
assert(not a.ok and balance()==5,"distance")
enabled=true;Catalog.roles.r.bufferId="other"
a=buy(player,"might","skill_might_d")
assert(not a.ok and balance()==5,"role")
Catalog.roles.r.bufferId="b";level=10
assert(not buy(player,"might","skill_might_d").ok and balance()==5,"stale grade not charged")
assert(buy(player,"might","skill_might_c").ok and balance()==0,"eligible C paid")
print("npc buffer runtime: 9 cases pass")
`;
await state.loadstring(pre+body+tests,"npc buffer test",true)();
state.destroy();