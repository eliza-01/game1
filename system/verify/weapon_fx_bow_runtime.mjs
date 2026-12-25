import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),read=p=>readFileSync(new URL(p,root),'utf8');
function lua(v){if(typeof v==='string')return JSON.stringify(v);if(typeof v==='number'||typeof v==='boolean')return String(v);if(Array.isArray(v))return `{${v.map(lua).join(',')}}`;return `{${Object.entries(v).map(([k,x])=>`[${lua(k)}]=${lua(x)}`).join(',')}}`}
const vm=await LuauState.createAsync({print:console.log});
try{const code=`
local Schema=${lua(JSON.parse(read('config/mechanics/enchant-fx-schema.json')))}
local V={};local vmt={}; local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt)end
function V.Dot(a,b)return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
function V.Cross(a,b)return vec(a.Y*b.Z-a.Z*b.Y,a.Z*b.X-a.X*b.Z,a.X*b.Y-a.Y*b.X)end
vmt.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
vmt.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
vmt.__mul=function(a,b)return vec(a.X*b,a.Y*b,a.Z*b)end
vmt.__unm=function(a)return a*-1 end
vmt.__index=function(a,k)if k=="Magnitude" then return math.sqrt(a:Dot(a)) elseif k=="Unit" then return a*(1/a.Magnitude)else return V[k]end end
local Vector3={new=vec,xAxis=vec(1,0,0),yAxis=vec(0,1,0),zAxis=vec(0,0,1)}
local function frame(pos,r,u,f)
 local t={Position=pos,RightVector=r,UpVector=u,LookVector=-f}
 function t:VectorToWorldSpace(a)return r*a.X+u*a.Y+f*a.Z end
 function t:VectorToObjectSpace(a)return vec(a:Dot(r),a:Dot(u),a:Dot(f))end
 function t:PointToObjectSpace(a)return self:VectorToObjectSpace(a-pos)end
 function t:ToObjectSpace(b)return frame(self:PointToObjectSpace(b.Position),self:VectorToObjectSpace(b.RightVector),self:VectorToObjectSpace(b.UpVector),self:VectorToObjectSpace(-b.LookVector))end
 return t
end
local function identity(pos)return frame(pos,Vector3.xAxis,Vector3.yAxis,Vector3.zAxis)end
local CFrame={Angles=function(x,y,z)
 local function rot(v)
 local a=vec(v.X*math.cos(z)-v.Y*math.sin(z),v.X*math.sin(z)+v.Y*math.cos(z),v.Z)
 local b=vec(a.X*math.cos(y)+a.Z*math.sin(y),a.Y,-a.X*math.sin(y)+a.Z*math.cos(y))
 return vec(b.X,b.Y*math.cos(x)-b.Z*math.sin(x),b.Y*math.sin(x)+b.Z*math.cos(x))end
 return frame(vec(0,0,0),rot(Vector3.xAxis),rot(Vector3.yAxis),rot(Vector3.zAxis))
end,lookAt=function(p,target,up)local f=(p-target).Unit;local r=up:Cross(f).Unit;return frame(p,r,f:Cross(r),f)end}
local Color3={}
function Color3.new(r,g,b)
 local out={R=r,G=g,B=b}
 function out:ToHex()return string.format("%02x%02x%02x",math.round(self.R*255),math.round(self.G*255),math.round(self.B*255))end
 function out:Lerp(target,t)return Color3.new(self.R+(target.R-self.R)*t,self.G+(target.G-self.G)*t,self.B+(target.B-self.B)*t)end
 return out
end
function Color3.fromHex(h)return Color3.new(tonumber(h:sub(1,2),16)/255,tonumber(h:sub(3,4),16)/255,tonumber(h:sub(5,6),16)/255)end
local NumberSequenceKeypoint={new=function(t,v,e)return {Time=t,Value=v,Envelope=e or 0}end}
local NumberSequence={new=function(v)return {Keypoints=if type(v)=="table" then v else {NumberSequenceKeypoint.new(0,v),NumberSequenceKeypoint.new(1,v)}}end}
local NumberRange={new=function(...)return {...}end};local ColorSequence={new=function(...)return {...}end};local ColorSequenceKeypoint={new=function(...)return {...}end};local Vector2={new=function(...)return {...}end}
local Enum={Material={Neon=1},TextureMode={Stretch=1,Wrap=2},NormalId={Front=1},ParticleOrientation={FacingCamera=1,VelocityParallel=2}}
local objects,emissions={},{};local liveConnections=0;local heartbeat;local now=0;local os={clock=function()return now end};local Instance={new=function(kind)local obj={Kind=kind};function obj:Emit(n)assert(self.Rate==0 and not self.Enabled and n==1);table.insert(emissions,{hex=self.Color[2]:ToHex(),parent=self.Parent})end;function obj:Destroy()self.dead=true;for _,child in ipairs(objects)do if child.Parent==self and not child.dead then child:Destroy()end end end;table.insert(objects,obj);return obj end}
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key)end}end
local game={GetService=function(_,key)if key=="RunService" then return {Heartbeat={Connect=function(_,f)liveConnections+=1;heartbeat=f;return {Disconnect=function()liveConnections-=1;heartbeat=nil end}end}}end return node(key)end}
local workspace={CurrentCamera=nil};local rootPart={IsA=function()return true end}
local script={Parent=node("weapon")}
local Palette=(function()\n${read('src/client/weapon/WeaponFxPalette.luau')}\nend)()
local Spiral=(function()\n${read('src/client/weapon/WeaponFxSpiral.luau')}\nend)()
local function require(ref)return if ref.Name=="WeaponFxSpiral" then Spiral elseif ref.Name=="EnchantFxSchema" then Schema elseif ref.Name=="WeaponFxPalette" then Palette else {ForCharacter=function()return rootPart end}end
local function tick(dt,n)for _=1,n do now+=dt;if heartbeat then heartbeat()end end end
local Preview=(function()\n${read('src/client/weapon/WeaponFxPreview.luau')}\nend)()
local function weapon(typeName,offset)
 local part={Parent=true,CFrame=identity(vec(0,0,0)),IsA=function(_,t)return t=="BasePart"end,IsDescendantOf=function()return true end}
 local grip={Parent=part,IsA=function(_,t)return t=="Attachment"end}
 local w={Parent=true,type=typeName}
 function w:GetAttribute(k)return self.type end;function w:FindFirstChild()return grip end
 function w:GetPivot()return identity(vec(0,0,0))end;function w:GetBoundingBox()return identity(vec(offset,0,0)),vec(10,1,1)end
 return w
end
local function named(name)for _,obj in ipairs(objects)do if obj.Name==name and not obj.dead then return obj end end error(name)end
local function totals(kind,name)local rate,n=0,0;for _,obj in ipairs(objects)do if not obj.dead and obj.Kind==kind and (name==nil or obj.Name==name)then n+=1;rate+=obj.Rate or 0 end end return rate,n end
local bow=weapon("bow",1);local g=Preview.Geometry(bow);assert(g.length==6 and g.reverseLength==4)
local fx=Preview.Create(bow);assert(fx.Bidirectional and fx.Length==10)
local s=table.clone(Schema.defaults);s.start=0;s.glowStart=0;s.glow=true;s.light=true
fx.Apply(s,true);assert(liveConnections==1)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.X-6)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.X+4)<.0001)
local rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==4 and n==2)
local _,lights=totals("PointLight");assert(lights==1)
local clamped=Preview.Normalize({length=301,glowLength=0});assert(clamped.length==300 and clamped.glowLength==10)
s.length=300;s.glowLength=250;fx.Apply(s,true)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.X-18)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.X+12)<.0001)
assert(math.abs(named("Game1FxGlowEnd").CFrame.Position.X-15)<.0001)
assert(math.abs(named("Game1FxGlowEndReverse").CFrame.Position.X+10)<.0001)
rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==4 and n==2)
s.length=100;s.glowLength=100
s.rotationZ=30;fx.Apply(s,true)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.Y-3)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.Y-2)<.0001)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.X-6*math.cos(math.rad(30)))<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.X+4*math.cos(math.rad(30)))<.0001)
s.rotationX=0;s.rotationY=30;s.rotationZ=0;fx.Apply(s,true)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.Z+3)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.Z+2)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.X+4*math.cos(math.rad(30)))<.0001)
s.rotationY=0;s.rotationZ=0;s.rotationX=90;fx.Apply(s,true)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.X-6)<.0001)
assert(math.abs(named("Game1FxBladeEndReverse").CFrame.Position.X+4)<.0001)
local draft=Preview.Normalize({rotationX=2,rotationY=-8,rotationZ=12,flamePalette={"#ff0000","#00ff00"},flameColorMode="queue"})
local styles=Preview.NewStyleDrafts(draft);local switched=Preview.SwitchStyle(styles,draft,"flow")
assert(switched.rotationX==2 and switched.rotationY==-8 and switched.rotationZ==12)
local restored=Preview.SwitchStyle(styles,switched,"lineage");assert(restored.flamePalette[2]=="#00ff00" and restored.flameColorMode=="queue")
local deterministic=Palette.Create(64,function(lo,hi)return lo end)
local config=Preview.Normalize({flamePalette={"#ff0000","#00ff00","#0000ff"},flameColorMode="replace",flame=true,flameStyle="particle"})
deterministic.Configure(config,0);local _,half=deterministic.Update(.5,0,1);assert(half:ToHex()~="ff0000" and half:ToHex()~="00ff00")
local _,end1=deterministic.Update(1,0,1);local _,end2=deterministic.Update(2,0,1);local _,end3=deterministic.Update(3,0,1)
assert(end1:ToHex()~=end2:ToHex() and end2:ToHex()~=end3:ToHex())
s.flameStyle="particle";s.particleRate=20;fx.Apply(s,true);rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==12 and n==2)
s.flameStyle="flow";s.flameRate=12;fx.Apply(s,true);rate,n=totals("ParticleEmitter","FlameWisps");assert(rate==12 and n==3)
s.flameStyle="ribbon";fx.Apply(s,true);rate,n=totals("ParticleEmitter");assert(n==0)
-- Random: six fixed-color emitters for 2 halves × 3 colors. Automatic rates
-- stay zero; one global schedule emits <=4/s and never repeats adjacent colors.
s.flameStyle="lineage";s.particleRate=4;s.flamePalette={"#ff0000","#00ff00","#0000ff"};s.flameColorMode="random";fx.Apply(s,true)
rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==0 and n==6)
tick(.025,40);assert(#emissions==4)
for i=2,#emissions do assert(emissions[i].hex~=emissions[i-1].hex and emissions[i].parent~=emissions[i-1].parent)end
local prior=#emissions;tick(.025,40);assert(#emissions-prior==4)
-- Queue uses the existing two emitters and changes color together at zero alpha.
s.flameColorMode="queue";s.flameBlink=false;s.flameBlinkHz=1;fx.Apply(s,true)
rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==4 and n==2)
tick(.025,20)
for _,obj in ipairs(objects)do if not obj.dead and obj.Name=="BladeFireParticles" then assert(obj.Color[2]:ToHex()=="00ff00");for _,point in ipairs(obj.Transparency.Keypoints)do assert(point.Value==1)end end end
-- Replace uses one smooth, shared color across both halves, no new emitters.
s.flameColorMode="replace";fx.Apply(s,true);tick(.025,20)
local replaced=nil
for _,obj in ipairs(objects)do if not obj.dead and obj.Name=="BladeFireParticles" then local hex=obj.Color[2]:ToHex();assert(hex~="ff0000" and hex~="00ff00" and hex~="0000ff");if replaced then assert(hex==replaced)else replaced=hex end end end
s.flameColorMode="random";s.flamePalette={"#ff0000","#ff0000"};fx.Apply(s,true);rate,n=totals("ParticleEmitter","BladeFireParticles");assert(rate==4 and n==2)
assert(liveConnections==1 and fx.IsValid());fx.Destroy();assert(liveConnections==0 and select(2,totals("Beam"))==0 and select(2,totals("PointLight"))==0)
local sword=weapon("sword",3);fx=Preview.Create(sword);assert(not fx.Bidirectional and fx.Length==8);s.rotationX=0;s.rotationY=0;s.rotationZ=0;s.flameStyle="lineage";fx.Apply(s,true)
assert(math.abs(named("Game1FxBladeEnd").CFrame.Position.X-8)<.0001 and select(2,totals("ParticleEmitter","BladeFireParticles"))==1)
fx.Destroy();assert(liveConnections==0)
-- Spiral uses the same Flame origin, blade length, rotation, and one shared clock.
local function cubes()
 local out={}
 for _,o in ipairs(objects)do if not o.dead and o.Name=="SpiralCube" then table.insert(out,o)end end
 return out
end
local spiralOnly=table.clone(Schema.defaults);spiralOnly.flame=false;spiralOnly.glow=false
spiralOnly.spiral=true;spiralOnly.spiralCount=5;spiralOnly.spiralRadius=.5;spiralOnly.spiralSpeed=.5
spiralOnly.spiralTurns=2;spiralOnly.spiralSize=.2;spiralOnly.start=1
spiralOnly.rotationZ=30
fx=Preview.Create(bow);fx.Apply(spiralOnly,true)
assert(#cubes()==5 and liveConnections==1 and select(2,totals("PointLight"))==0)
local first,reverse=named("Game1FxBladeStart").CFrame,named("Game1FxBladeStartReverse").CFrame
local dir,rev=first.LookVector,reverse.LookVector
local forwardCount,reverseCount=0,0
for _,c in ipairs(cubes())do
 assert(c.Material==Enum.Material.Neon and c.Anchored and not c.CanCollide and not c.CanTouch and not c.CanQuery and not c.CastShadow)
 assert(c.Color:ToHex()==Schema.defaults.flameColor:sub(2))
 assert(c.Size.X==.2 and c.Size.Y==.2 and c.Size.Z==.2)
 local p=c.CFrame.Position
 local forward=(p-first.Position):Dot(dir);local back=(p-reverse.Position):Dot(rev)
 local d,o=if forward>=0 then dir else rev,if forward>=0 then first.Position else reverse.Position
 local delta=p-o
 assert(math.abs((delta-d*delta:Dot(d)).Magnitude-.5)<1e-5)
 if forward>=0 then assert(forward<=5);forwardCount+=1 else assert(back>=0 and back<=3);reverseCount+=1 end
end
assert(forwardCount==3 and reverseCount==2)
local c=cubes()[1];local pos=c.CFrame.Position
tick(.04,1);assert((c.CFrame.Position-pos).Magnitude>.01)
spiralOnly.spiralCount=8;spiralOnly.spiralColorAuto=false;spiralOnly.spiralColor="#00ff00";fx.Apply(spiralOnly,true)
assert(#cubes()==8 and cubes()[1]==c and c.Color:ToHex()=="00ff00")
spiralOnly.spiralCount=100;fx.Apply(spiralOnly,true);assert(#cubes()==8)
spiralOnly.spiralCount=1;fx.Apply(spiralOnly,true);assert(#cubes()==1)
fx.Apply(spiralOnly,true,false);assert(#cubes()==0 and liveConnections==0)
fx.Apply(spiralOnly,true,true);assert(#cubes()==1 and liveConnections==1)
fx.Destroy();assert(#cubes()==0 and liveConnections==0)
fx=Preview.Create(sword)
spiralOnly.spiralCount=4;spiralOnly.rotationZ=0;spiralOnly.spiralColorAuto=true;spiralOnly.flame=true
spiralOnly.flameColorMode="replace";spiralOnly.flamePalette={"#ff0000","#00ff00","#0000ff"};fx.Apply(spiralOnly,false)
assert(#cubes()==4 and liveConnections==1)
tick(.04,10);local color=cubes()[1].Color:ToHex()
assert(color~="ff0000" and color~="00ff00" and color~="0000ff")
for _,obj in ipairs(cubes())do assert(obj.Color:ToHex()==color)end
fx.Destroy();assert(#cubes()==0 and liveConnections==0)
print("PASS: isolated spiral only, shared origin/tilt and axis radius, bow 3+2 count, pool reuse, bounds, auto/manual color, LOD and cleanup")
print("PASS: bow geometry/tilt, four styles, palette modes, shared no-repeat scheduler, forced zero-alpha Queue, smooth Replace, rate/light/heartbeat budgets, cleanup")
`;try{await vm.loadstring(code,'bow-fx',true)()}catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);console.log('FAILED LINE',line,code.split('\n')[line-1]);throw e}}finally{vm.destroy()}
