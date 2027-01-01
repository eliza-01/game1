import {readFileSync} from "node:fs";
import {LuauState} from "luau-web";
const state=await LuauState.createAsync();
const modules={
 BalanceRegistry:"src/shared/balance",Balance:"src/shared/balance",EquipmentGrade:"src/shared/balance",CriticalStats:"src/shared/balance",
 CharacterStatsConfig:"src/shared/character",BuffDefinitions:"src/shared/combat",CharacterStatsService:"src/server/character",
 SkillEffects:"src/server/combat",ZoneVolumeIndex:"src/shared/world",LocationRegistry:"src/shared/world",
 HomeRunService:"src/server/character",CharacterMovementConfig:"src/shared/character"
};
const manifest=JSON.parse(readFileSync("assets/manifests/locations.json","utf8"));
const lua=v=>v===null?"nil":Array.isArray(v)?'{'+v.map(lua).join(',')+'}':typeof v==='object'?'{'+Object.entries(v).map(([k,val])=>'['+JSON.stringify(k)+']='+lua(val)).join(',')+'}':JSON.stringify(v);
const registry={records:Object.values(manifest.records).map(({locationId,name,parts,placeId})=>({locationId,name,parts,placeId}))};
const pre=String.raw`
local function signal()
 local handlers={}
 local s={}
 function s:Connect(fn) table.insert(handlers,fn); return {Disconnect=function() end} end
 function s:Fire(...) for _,fn in ipairs(handlers) do fn(...) end end
 return s
end
local vmt={}
local function v(x,y,z) return setmetatable({X=x,Y=y,Z=z},vmt) end
vmt.__index=function(a,k) if k=="Magnitude" then return math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z) end end
vmt.__sub=function(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vmt.__mul=function(a,n) return v(a.X*n,a.Y*n,a.Z*n) end
local Vector3={new=v}
local CFrame={new=function(x,y,z,r00,r01,r02,r10,r11,r12,r20,r21,r22)
 local cf={Position=v(x,y,z)}
 function cf:PointToObjectSpace(point)
  local d=point-self.Position
  return v(r00*d.X+r10*d.Y+r20*d.Z,r01*d.X+r11*d.Y+r21*d.Z,r02*d.X+r12*d.Y+r22*d.Z)
 end
 return cf
end}
local function obj(name)
 local children={};local o={Name=name}
 function o:WaitForChild(n) if not children[n] then children[n]=obj(n);children[n].Parent=o end;return children[n] end
 return o
end
local root=obj("root");local script={Parent=root:WaitForChild("mod")}
local now,timers=0,{}
local task={delay=function(t,f)table.insert(timers,{at=now+t,f=f})end,spawn=function()end}
local storage=obj("ReplicatedStorage")
local player={Character=nil}
local PlayerRemoving,Heartbeat=signal(),signal()
local Players={GetPlayers=function()return {player}end,GetPlayerFromCharacter=function(_,m)return m==player.Character and player or nil end, PlayerRemoving=PlayerRemoving}
local Workspace={GetServerTimeNow=function()return now end}
local RS={Heartbeat=Heartbeat}
local HttpService={JSONDecode=function()return FIXTURE_REGISTRY end}
local game={PlaceId=0,GetService=function(_,n)
 if n=="Players" then return Players elseif n=="Workspace" then return Workspace elseif n=="RunService" then return RS elseif n=="HttpService" then return HttpService else return storage end
end}
local Color3={fromRGB=function(...)return {...}end}
local function makeCharacter(position)
 local m={Parent=true,root={Position=position},attrs={CustomCharacter=true},Destroying=signal(),signals={}}
 function m:GetAttribute(n)return self.attrs[n]end
 function m:SetAttribute(n,val)self.attrs[n]=val;if self.signals[n] then self.signals[n]:Fire() end end
 function m:GetAttributeChangedSignal(n) self.signals[n]=self.signals[n] or signal();return self.signals[n] end
 return m
end
local cache={DamageService={},GameplayTestIsolation={Allows=function()return true end},CharacterHealing={},
 CharacterSpatialRoot={Get=function(p)return p.Character and p.Character.Parent and p.Character.root or nil end}}
local mods={}
local function require(ref) if not cache[ref.Name] then cache[ref.Name]=assert(mods[ref.Name],ref.Name)() end;return cache[ref.Name] end
`;
let source='local FIXTURE_REGISTRY='+lua(registry)+'\n'+pre;
for(const [name,path] of Object.entries(modules)){
 const file=path+'/'+name+'.luau';const code=readFileSync(file,"utf8");
 state.loadstring(code,file,true);source+='\nmods.'+name+'=function()\n'+code+'\nend\n';
}
for(const file of ["src/client/combat/BuffHud.luau","src/client/combat/BuffIconView.luau","src/server/bootstrap/ServiceCatalog.luau"])state.loadstring(readFileSync(file,"utf8"),file,true);
const tests=String.raw`
local buffs=require({Name="BuffDefinitions"});local stats=require({Name="CharacterStatsService"});local effects=require({Name="SkillEffects"})
local service=require({Name="HomeRunService"});local speed=require({Name="CharacterMovementConfig"})
assert(buffs.HomeRun.id=="skill_home_run" and buffs.HomeRun.power==2 and #buffs.Rows==5 and #buffs.HudRows==6)
assert(buffs.Resolve("home_run",30)==nil and buffs.ById.skill_home_run==nil)
local model=makeCharacter(v(-3500,5,0));player.Character=model;stats.Initialize(model,1)
local ordinary=model:GetAttribute("RunSpeed")
service.Start()
assert(model:GetAttribute("BuffActive_home_run")==true and model:GetAttribute("RunSpeed")==ordinary*2)
assert(speed.RobloxSpeed(nil,model:GetAttribute("RunSpeed"),"Run")==speed.RobloxSpeed(nil,ordinary,"Run")*2)
assert(not effects.Apply(model,model,buffs.HomeRun,true),"passive cannot be cast or purchased")
local wind=buffs.Resolve("wind",1);assert(effects.Apply(model,model,wind,true))
assert(model:GetAttribute("RunSpeed")==2*(ordinary+wind.power),"Home Run multiplies Wind")
stats.SetModifierSource(model,"gear",{RunSpeed=7});assert(model:GetAttribute("RunSpeed")==2*(ordinary+wind.power+7))
local function move(x,y,z,on)
 model.root.Position=v(x,y,z);Heartbeat:Fire(.16)
 assert((model:GetAttribute("BuffActive_home_run")==true)==on,("unexpected buff at %s %s %s"):format(x,y,z))
 assert(model:GetAttribute("RunSpeed")==((ordinary+wind.power+7)*(if on then 2 else 1)))
end
-- Canonical five: Hub expanded cliff, ridge, entrance edge, and every village.
move(-3815,3,-250,true);move(-3240,32,-40,true);move(-3270,3,48,true)
move(-3265,3,48,false);move(-3240,5,48,false);move(-3000,6,80,false)
move(-5300,6,0,true);move(-3500,6,-1800,true);move(-3500,6,1800,true);move(-5300,6,1800,true)
move(355,5,-259,false);move(-3000,6,80,false);move(-3500,5,0,true)
model:SetAttribute("LifeState","Dead");Heartbeat:Fire(.16)
assert(not model:GetAttribute("BuffActive_home_run"),"death must clear zone effect")
model=makeCharacter(v(-3500,5,0));player.Character=model;stats.Initialize(model,1);Heartbeat:Fire(.16)
assert(model:GetAttribute("RunSpeed")==ordinary*2)
stats.Initialize(model,1);Heartbeat:Fire(.16);assert(model:GetAttribute("RunSpeed")==ordinary*2)
PlayerRemoving:Fire(player);assert(not model:GetAttribute("BuffActive_home_run") and model:GetAttribute("RunSpeed")==ordinary)
print("PASS: actual canonical five volumes, Hub entrance exclusion, Farm_01 exclusion, teleport, x2 with gear and Wind, death, respawn, reinitialize, no cast/shop")
`;
try {await state.loadstring(source+tests,"home-run-runtime",true)()} finally {state.destroy()}
