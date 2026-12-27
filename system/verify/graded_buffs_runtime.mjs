import {readFileSync} from "node:fs";
import {LuauState} from "luau-web";
const state=await LuauState.createAsync();
const modules={BalanceRegistry:"src/shared/balance",Balance:"src/shared/balance",EquipmentGrade:"src/shared/balance",CriticalStats:"src/shared/balance",CharacterStatsConfig:"src/shared/character",BuffDefinitions:"src/shared/combat",CharacterStatsService:"src/server/character",SkillEffects:"src/server/combat",CharacterAttackCadence:"src/shared/combat"};
const pre=String.raw`
local function obj(name)
 local children={};local o={Name=name}
 function o:WaitForChild(n)if not children[n] then children[n]=obj(n);children[n].Parent=o end;return children[n] end
 return o
end
local root=obj("root");local script={Parent=root:WaitForChild("mod")}
local now,timers=0,{}
local task={delay=function(t,f)table.insert(timers,{at=now+t,f=f})end,spawn=function()end}
local function advance(t)
 while true do table.sort(timers,function(a,b)return a.at<b.at end);if not timers[1] or timers[1].at>t then break end
  local cb=table.remove(timers,1);now=cb.at;cb.f() end;now=t
end
local storage=obj("ReplicatedStorage")
local Players={GetPlayerFromCharacter=function(_,m)return m.player end}
local Workspace={GetServerTimeNow=function()return now end}
local game={GetService=function(_,n)if n=="Players" then return Players elseif n=="Workspace" then return Workspace else return storage end end}
local Color3={fromRGB=function(...)return {...}end}
local function model()
 local m={Parent=true,player=true,attrs={},Destroying={Connect=function()return {Disconnect=function()end}end}}
 function m:GetAttribute(n)return self.attrs[n]end
 function m:SetAttribute(n,v)self.attrs[n]=v end
 function m:GetAttributeChangedSignal()return self.Destroying end
 return m
end
local cache={DamageService={},GameplayTestIsolation={Allows=function()return true end},CharacterHealing={}}
local mods={}
local function require(ref) if not cache[ref.Name] then cache[ref.Name]=assert(mods[ref.Name],ref.Name)() end;return cache[ref.Name] end
`;
let source=pre;
for(const [name,path] of Object.entries(modules)){const file=`${path}/${name}.luau`;const code=readFileSync(file,"utf8");state.loadstring(code,file,true);source+=`\nmods.${name}=function()\n${code}\nend\n`}
for(const file of ["src/client/combat/BuffHud.luau","src/client/combat/BuffIconView.luau","src/client/npc/NpcBufferController.luau","src/server/npc/NpcBufferService.luau","src/server/npc/BufferEffects.luau","src/server/dev/GameplayTestService.luau"])state.loadstring(readFileSync(file,"utf8"),file,true);
const tests=String.raw`
local buffs=require({Name="BuffDefinitions"});local stats=require({Name="CharacterStatsService"});local effects=require({Name="SkillEffects"})
local gradeNames={"D","C","B","A","S","S+","SS","SS+","SSS","SSS+"}
local count=0;for _ in pairs(buffs.ById)do count+=1 end;assert(count==50 and #buffs.Rows==5)
for _,effect in {"might","earth","life","wind","haste"} do
 for i,grade in ipairs(gradeNames)do local lo=math.max(1,(i-1)*10);local hi=if i==10 then 100 else i*10-1
  local row=buffs.Resolve(effect,lo);assert(row.grade==grade and buffs.Resolve(effect,hi)==row and not buffs.Eligible(row,lo-1) and not buffs.Eligible(row,hi+1))
 end
end
local m=model();stats.Initialize(m,9);local speed=m:GetAttribute("AttackSpeed");local d=buffs.Resolve("haste",9);local c=buffs.Resolve("haste",10)
assert(d.power==20 and c.power==24)
assert(not effects.Apply(m,m,c,true),"cannot receive C at level 9")
assert(effects.Apply(m,m,d,true) and math.abs(m:GetAttribute("AttackSpeed")-speed*1.2)<.00001)
assert(math.abs(m:GetAttribute("BuffGain_haste")-speed*.2)<.00001)
local expires=m:GetAttribute("BuffUntil_haste");local might=buffs.Resolve("might",9);assert(effects.Apply(m,m,might,true))
advance(5);stats.SetProgressionLevel(m,10)
assert(m:GetAttribute("BuffSkill_haste")==d.id and m:GetAttribute("BuffUntil_haste")==expires and effects.IsActive(m,"might"))
assert(not effects.Apply(m,m,d,true),"cannot renew D after level 10")
assert(effects.Apply(m,m,c,true) and m:GetAttribute("BuffSkill_haste")==c.id and math.abs(m:GetAttribute("AttackSpeed")-speed*1.24)<.00001)
advance(expires+.1);assert(effects.IsActive(m,"haste") and not effects.IsActive(m,"might"),"old timer must not clear C")
advance(606);assert(not effects.IsActive(m,"haste") and m:GetAttribute("BuffSkill_haste")==nil and m:GetAttribute("BuffGain_haste")==nil and m:GetAttribute("AttackSpeed")==speed)
print("PASS graded buffs: 50 profiles, 100 boundaries, Haste stats, level-up persistence, stale grade, replacement and expiry")
`;
await state.loadstring(source+tests,"graded buffs runtime",true)();state.destroy();
