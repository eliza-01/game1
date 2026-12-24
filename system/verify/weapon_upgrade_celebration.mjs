import {readFileSync} from "node:fs";
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||"luau-web");
const base=new URL("../../",import.meta.url),read=p=>readFileSync(new URL(p,base),"utf8");
const config=JSON.parse(read("config/mechanics/enchant-presets.json")).presentation;
const vm=await LuauState.createAsync({print:console.log});
try{
const code=`
local made,emitted,cleanups={},{},{}
local Instance={new=function(kind)
 local o={kind=kind}
 function o:Emit(q)table.insert(emitted,{object=self,count=q})end
 table.insert(made,o);return o
end}
local Debris={AddItem=function(_,obj,seconds)table.insert(cleanups,{object=obj,seconds=seconds})end}
local game={GetService=function()return Debris end}
local NumberRange={new=function(a,b)return {Min=a,Max=b or a} end}
local NumberSequence={new=function(x)return x end};local NumberSequenceKeypoint={new=function(...)return {...}end}
local Vector3={new=function(x,y,z)return {X=x,Y=y,Z=z}end}
local Vector2={new=function(x,y)return {X=x,Y=y}end}
local Color3={}
function Color3.new(r,g,b)return {r=r,g=g,b=b,Lerp=function(self,c,t)return Color3.new(self.r+(c.r-self.r)*t,self.g+(c.g-self.g)*t,self.b+(c.b-self.b)*t)end}end
function Color3.fromRGB(r,g,b)return Color3.new(r/255,g/255,b/255)end
local ColorSequence={new=function(a,b)return {a,b}end}
local Enum={NormalId={Top="Top"}}
local root={IsA=function(_,kind)return kind=="BasePart"end}
local character={FindFirstChild=function(_,key)if key=="RootCollider" then return root end end}
local Celebration=(function()\n${read("src/client/inventory/WeaponUpgradeCelebration.luau")}\nend)()
local presentation={fireworkHeight=${config.fireworkHeight},fireworkSeconds=${config.fireworkSeconds},fireworkParticles=${config.fireworkParticles},smokeSeconds=${config.smokeSeconds},smokeParticles=${config.smokeParticles}}
Celebration.Show(character,true,presentation)
assert(#emitted==6 and made[1].Position.Y==6 and cleanups[1].seconds==presentation.fireworkSeconds+.1)
local total,colors=0,{}
for _,row in ipairs(emitted)do
 total+=row.count
 assert(row.object.Rate==0 and row.object.Lifetime.Max==presentation.fireworkSeconds)
 local color=row.object.Color[1];colors[tostring(color.r)..":"..tostring(color.g)..":"..tostring(color.b)]=true
end
local variants=0;for _ in pairs(colors)do variants+=1 end
assert(total==presentation.fireworkParticles and variants==6)
Celebration.Show(character,false,presentation)
assert(#emitted==7 and emitted[7].count==presentation.smokeParticles and cleanups[2].seconds==presentation.smokeSeconds+.1)
print("Upgrade fireworks: six colors, configured exact particle count, duration and height, unchanged smoke PASS")
`;
await vm.loadstring(code,"upgrade-celebration",true)();
}finally{vm.destroy()}
